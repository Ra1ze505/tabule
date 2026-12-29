import ApplicationServices
import Foundation
import TabuleCore

enum AX {
    static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? {
        value(element, name) as? String
    }

    static func element(_ parent: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = value(parent, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func rect(_ element: AXUIElement) -> CGRect? {
        guard let pos = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute),
              CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var result = CGRect.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &result.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &result.size) else { return nil }
        return result
    }

    static func set(_ element: AXUIElement, _ name: String, _ enabled: Bool) -> Bool {
        AXUIElementSetAttributeValue(element, name as CFString, enabled ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }
}

struct ApplicationInfo: Sendable {
    let name: String
    let hidden: Bool
}

struct Snapshot: Sendable {
    let windows: [WindowInfo]
    let focused: WindowKey?
}

private struct Surface {
    let key: WindowKey
    let bounds: CGRect
    let title: String
    let onscreen: Bool

    init(key: WindowKey, bounds: CGRect, title: String, onscreen: Bool) {
        self.key = key
        self.bounds = bounds
        self.title = title
        self.onscreen = onscreen
    }

    init?(_ row: [String: Any], apps: [pid_t: ApplicationInfo]) {
        guard let owner = row[kCGWindowOwnerPID as String] as? pid_t, apps[owner] != nil,
              let number = row[kCGWindowNumber as String] as? CGWindowID,
              (row[kCGWindowLayer as String] as? Int) == 0,
              let data = row[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: data), rect.width >= 70, rect.height >= 44 else { return nil }
        key = WindowKey(owner, number)
        bounds = rect
        title = row[kCGWindowName as String] as? String ?? ""
        onscreen = row[kCGWindowIsOnscreen as String] as? Bool ?? false
    }
}

/// All cross-process Accessibility calls run away from the keyboard tap and AppKit.
actor WindowServer {
    private var references: [WindowKey: AXUIElement] = [:]
    private var cursors = [pid_t: UInt64]()
    private var lastScan = [pid_t: ContinuousClock.Instant]()

    private func surfaces(apps: [pid_t: ApplicationInfo], spaces: Spaces.Inventory?) -> [Surface] {
        let rows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
        var items = (rows as? [[String: Any]] ?? []).compactMap { Surface($0, apps: apps) }
        // Some versions omit inactive fullscreen windows from the public inventory.
        if let spaces {
            let missing = spaces.ids.subtracting(items.map { $0.key.number })
            if !missing.isEmpty {
                // CGWindowListCreateDescriptionFromArray expects raw window IDs, not CFNumbers.
                let pointers = missing.map { UnsafeRawPointer(bitPattern: UInt($0)) }
                let array = pointers.withUnsafeBufferPointer { buffer in
                    CFArrayCreate(nil, UnsafeMutablePointer(mutating: buffer.baseAddress), buffer.count, nil)
                }
                if let array, let extra = CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]] {
                    items += extra.compactMap { Surface($0, apps: apps) }
                }
            }
        }
        return items
    }

    private func appElement(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.08)
        return element
    }

    func snapshot(apps: [pid_t: ApplicationInfo], front: pid_t?) -> Snapshot {
        let spaces = Spaces.inventory()
        var rows = surfaces(apps: apps, spaces: spaces)
        var keys = Set(rows.map(\.key))
        references = references.filter { keys.contains($0.key) }
        cursors = cursors.filter { apps[$0.key] != nil }
        lastScan = lastScan.filter { apps[$0.key] != nil }
        var focused: WindowKey?
        var records = [WindowKey: WindowInfo]()
        let byApp = Dictionary(grouping: rows, by: { $0.key.pid })
        var scanBudget = Duration.milliseconds(110)
        for (pid, app) in apps {
            var group = byApp[pid] ?? []
            let root = appElement(pid)
            var elements = AX.value(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
            let focus = AX.element(root, kAXFocusedWindowAttribute)
            if let focus { elements.append(focus) }
            if let main = AX.element(root, kAXMainWindowAttribute) { elements.append(main) }
            var assigned = Set<WindowKey>()
            for element in elements {
                let key: WindowKey
                if let id = Spaces.id(element) {
                    key = WindowKey(pid, id)
                } else {
                    // Public fallback when the optional AX-to-CG bridge is unavailable.
                    guard let bounds = AX.rect(element) else { continue }
                    let name = AX.string(element, kAXTitleAttribute) ?? ""
                    let candidates = group.filter { $0.bounds.integral == bounds.integral && !assigned.contains($0.key) }
                    guard let match = candidates.first(where: { $0.title == name }) ?? candidates.first else { continue }
                    key = match.key
                }
                if !keys.contains(key) {
                    // AX is authoritative for hidden and minimized windows. Some have no
                    // WindowServer surface while in the Dock, even with optionAll.
                    guard AX.string(element, kAXRoleAttribute) == kAXWindowRole,
                          let rect = AX.rect(element), rect.width >= 70, rect.height >= 44 else { continue }
                    let subrole = AX.string(element, kAXSubroleAttribute)
                    let minimized = AX.value(element, kAXMinimizedAttribute) as? Bool == true
                    guard minimized || app.hidden || spaces?.ids.contains(key.number) == true ||
                          subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { continue }
                    let row = Surface(key: key, bounds: rect, title: "", onscreen: false)
                    keys.insert(key)
                    group.append(row)
                    rows.append(row)
                }
                references[key] = element
                assigned.insert(key)
                if pid == front, let focus, CFEqual(element, focus) { focused = key }
            }
            let missing = group.filter {
                references[$0.key] == nil && (spaces?.elsewhere.contains($0.key.number) == true || !$0.onscreen)
            }
            if !missing.isEmpty, scanBudget > .zero,
               lastScan[pid].map({ $0.duration(to: .now) > .seconds(2) }) ?? true {
                let scanStart = ContinuousClock.now
                var cursor = cursors[pid, default: 0]
                let found = Spaces.resolveMissing(pid: pid, ids: Set(missing.map { $0.key.number }),
                                                  cursor: &cursor, budget: .milliseconds(24))
                for (id, element) in found { references[WindowKey(pid, id)] = element }
                scanBudget -= scanStart.duration(to: .now)
                cursors[pid] = cursor
                lastScan[pid] = .now
            }
            for surface in group {
                let key = surface.key
                var minimized = false
                var title = surface.title
                if let element = references[key] {
                    guard AX.string(element, kAXRoleAttribute) == kAXWindowRole else {
                        references[key] = nil
                        continue
                    }
                    let subrole = AX.string(element, kAXSubroleAttribute)
                    if subrole == kAXFloatingWindowSubrole || subrole == "AXSystemFloatingWindow" { continue }
                    minimized = AX.value(element, kAXMinimizedAttribute) as? Bool ?? false
                    if title.isEmpty { title = AX.string(element, kAXTitleAttribute) ?? "" }
                } else {
                    // Keep a cross-Space window available while its AX element is being resolved.
                    guard !title.isEmpty, spaces?.elsewhere.contains(key.number) == true else { continue }
                }
                records[key] = WindowInfo(id: key, title: title.isEmpty ? app.name : title,
                                          size: surface.bounds.size, minimized: minimized, hidden: app.hidden,
                                          visible: surface.onscreen)
            }
        }
        let windows = rows.compactMap { records.removeValue(forKey: $0.key) }
        #if DEBUG
        if CommandLine.arguments.contains("--probe") {
            let other = rows.filter { spaces?.elsewhere.contains($0.key.number) == true }
            print("CG+AX candidates=\(rows.count) other=\(other.count) mapped=\(other.filter { references[$0.key] != nil }.count) unresolvedPIDs=\(cursors.count)")
        }
        #endif
        if focused == nil { focused = windows.first { $0.id.pid == front && $0.visible }?.id }
        return Snapshot(windows: windows, focused: focused)
    }

    private func target(_ key: WindowKey) -> AXUIElement? {
        if let cached = references[key], AX.string(cached, kAXRoleAttribute) == kAXWindowRole,
           Spaces.id(cached).map({ $0 == key.number }) ?? true { return cached }
        let app = appElement(key.pid)
        let local = AX.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let item = local.first(where: { Spaces.id($0) == key.number }) {
            references[key] = item
            return item
        }
        var cursor: UInt64 = 0
        let resolved = Spaces.resolveMissing(pid: key.pid, ids: [key.number],
                                             cursor: &cursor, budget: .milliseconds(350))[key.number]
        references[key] = resolved
        return resolved
    }

    func raise(_ key: WindowKey) -> Bool {
        guard let element = target(key) else { return false }
        if AX.value(element, kAXMinimizedAttribute) as? Bool == true {
            _ = AX.set(element, kAXMinimizedAttribute, false)
        }
        let main = AX.set(element, kAXMainAttribute, true)
        let raised = AXUIElementPerformAction(element, kAXRaiseAction as CFString) == .success
        _ = AX.set(element, kAXFocusedAttribute, true)
        return main || raised
    }

    func focused(_ key: WindowKey) -> Bool {
        guard let current = AX.element(appElement(key.pid), kAXFocusedWindowAttribute) else { return false }
        if let id = Spaces.id(current) { return id == key.number }
        return references[key].map { CFEqual($0, current) } ?? false
    }

    func perform(_ action: WindowAction, on key: WindowKey) -> Bool {
        guard let element = target(key) else { return false }
        switch action {
        case .minimize: return AX.set(element, kAXMinimizedAttribute, true)
        case .close:
            guard let button = AX.element(element, kAXCloseButtonAttribute) else { return false }
            return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        case .quit: return false // NSRunningApplication handles normal termination.
        }
    }
}
