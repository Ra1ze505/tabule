#if DEBUG
import AppKit
import TabuleCore

extension Diagnostics {
    static func testPreviews() async -> Bool {
        guard #available(macOS 14.4, *) else { print("Requires macOS 14.4"); return false }
        let targets = [NSColor.red, NSColor.blue].enumerated().map { index, color in
            let window = NSWindow(contentRect: NSRect(x: 180 + index * 64, y: 120, width: 380, height: 190),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "Tabule · Preview Test"
            window.backgroundColor = color
            window.isReleasedWhenClosed = false
            window.orderFrontRegardless()
            return window
        }
        defer { targets.forEach { $0.close() } }
        try? await Task.sleep(for: .milliseconds(300))
        let previews = Previews()
        let windows = targets.map {
            WindowInfo(id: WindowKey(getpid(), UInt32($0.windowNumber)), title: $0.title, size: $0.frame.size)
        }
        previews.refresh(windows)
        for _ in 0..<40 {
            if windows.allSatisfy({ previews[$0.id] != nil }) { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        for (i, win) in windows.enumerated() {
            guard let image = previews[win.id], let data = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: data),
                  let center = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB),
                  (i == 0 ? center.redComponent : center.blueComponent) > 0.8,
                  (i == 0 ? center.blueComponent : center.redComponent) < 0.2 else {
                print("FAIL captured color or missing preview at index \(i), error=\(previews.accessError)")
                return false
            }
            print("PASS #\(i + 1) preview \(bitmap.pixelsWide)x\(bitmap.pixelsHigh) correct content")
        }
        previews.trim([])
        return windows.allSatisfy { previews[$0.id] == nil }
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ text: String) { description = text }
    }

    /// Only perform actions on the disposable child process launched here.
    static func smoke() async throws {
        guard AXIsProcessTrusted() else { throw Failure("Accessibility required") }
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: ".build/TabuleFixture")
        let previous = NSWorkspace.shared.frontmostApplication
        try helper.run()
        defer {
            if helper.isRunning { helper.terminate() }
            previous?.activate(options: [])
        }
        let pid = helper.processIdentifier
        let server = WindowServer()
        let apps = [pid: ApplicationInfo(name: "Tabule Fixture", hidden: false)]
        func snapshot() async -> [WindowInfo] { await server.snapshot(apps: apps, front: pid).windows }
        try await Task.sleep(for: .milliseconds(750))
        let windows = await snapshot()
        guard windows.count == 2, windows[0].id != windows[1].id,
              windows.allSatisfy({ $0.id.pid == pid && $0.title == "Tabule Fixture" }),
              let application = NSRunningApplication(processIdentifier: pid) else {
            throw Failure("Expected two fixture windows, got \(windows.count)")
        }
        print("PASS two different IDs for two windows with the same title")
        let tap = KeyboardTap()
        guard tap.start() else { throw Failure("Keyboard tap unavailable") }
        tap.stop()
        print("PASS install and remove the keyboard event tap")
        let target = windows[1].id
        if CGPreflightScreenCaptureAccess() {
            let previews = Previews()
            previews.refresh(windows)
            for _ in 0..<40 {
                if windows.allSatisfy({ previews[$0.id] != nil }) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard windows.allSatisfy({ previews[$0.id] != nil }) else { throw Failure("Capture") }
            print("PASS previews captured")
        } else { print("SKIP screen capture: permission not granted") }
        let panel = SwitchPanel()
        panel.show(windows.map { Card(info: $0, icon: application.icon, preview: nil) }, index: 1, newSession: true)
        try await Task.sleep(for: .milliseconds(150))
        panel.hide()
        for key in [target, windows[0].id, target] {
            guard await server.raise(key) else { throw Failure("raise") }
            application.activate(options: [])
            try await Task.sleep(for: .milliseconds(160))
            guard await server.focused(key) else { throw Failure("wrong focus") }
        }
        print("PASS panel and three focus transitions")
        if CommandLine.arguments.contains("--fullscreen") {
            try await testSpaces(app: application, server: server, apps: apps,
                                 fullscreen: target, other: windows[0].id)
        }
        guard await server.perform(.minimize, on: target) else { throw Failure("minimize") }
        try await Task.sleep(for: .milliseconds(480))
        guard await snapshot().contains(where: { $0.id == target && $0.minimized }) else { throw Failure("minimized inventory") }
        guard await server.raise(target) else { throw Failure("restore") }
        try await Task.sleep(for: .milliseconds(480))
        guard await server.focused(target) else { throw Failure("restore focus") }
        print("PASS minimize and restore")
        _ = application.hide()
        try await Task.sleep(for: .milliseconds(300))
        let hiddenApps = [pid: ApplicationInfo(name: "Tabule Fixture", hidden: application.isHidden)]
        let hidden = await server.snapshot(apps: hiddenApps, front: nil).windows
        guard hidden.count == 2, hidden.allSatisfy(\.hidden) else { throw Failure("hidden inventory") }
        application.unhide()
        try await Task.sleep(for: .milliseconds(350))
        print("PASS hidden application retains both cards")
        guard await server.perform(.close, on: target) else { throw Failure("close") }
        try await Task.sleep(for: .milliseconds(360))
        guard await snapshot().map(\.id) == [windows[0].id] else { throw Failure("close selected only") }
        guard application.terminate() else { throw Failure("quit") }
        try await Task.sleep(for: .milliseconds(350))
        guard !helper.isRunning else { throw Failure("quit request") }
        print("PASS close only the selected window and quit the fixture")
    }

    private static func testSpaces(app: NSRunningApplication, server: WindowServer,
                                   apps: [pid_t: ApplicationInfo], fullscreen: WindowKey,
                                   other: WindowKey) async throws {
        let root = AXUIElementCreateApplication(fullscreen.pid)
        let local = AX.value(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let element = local.first(where: { Spaces.id($0) == fullscreen.number }) else {
            throw Failure("fullscreen fixture not found")
        }
        let count = Spaces.inventory()?.count ?? 0
        guard AX.set(element, "AXFullScreen", true) else { throw Failure("fullscreen transition denied") }
        defer { _ = AX.set(element, "AXFullScreen", false) }
        try await Task.sleep(for: .milliseconds(1550))
        guard let space = Spaces.inventory(), space.count > count else { throw Failure("expected a new fullscreen Space") }
        let isolated = WindowServer()
        let windows = await isolated.snapshot(apps: apps, front: app.processIdentifier).windows
        print("Fullscreen Space count=\(space.count) otherOnInactiveSpace=\(space.elsewhere.contains(other.number)) cards=\(windows.count)")
        guard Set(windows.map(\.id)) == Set([fullscreen, other]) else { throw Failure("cold discovery of fullscreen and background desktop") }
        for key in [other, fullscreen] {
            _ = await isolated.raise(key)
            app.activate(options: [])
            try await Task.sleep(for: .milliseconds(950))
            let focused = await isolated.focused(key)
            let visible = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            let onScreen = visible.contains { ($0[kCGWindowNumber as String] as? UInt32) == key.number }
            guard focused, onScreen else { throw Failure("cross-Space focus=\(focused), onScreen=\(onScreen)") }
        }
        guard AX.set(element, "AXFullScreen", false) else { throw Failure("exit fullscreen") }
        try await Task.sleep(for: .milliseconds(1450))
        print("PASS discover and focus both directions across fullscreen Space")
    }
}
#endif
