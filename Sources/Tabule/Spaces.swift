import ApplicationServices
import Foundation

/// Undocumented entry points are optional and isolated here. No hard link to SkyLight.
enum Spaces {
    private typealias NumberFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias RemoteFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias ConnectionFn = @convention(c) () -> Int32
    private typealias DisplaysFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias WindowsFn = @convention(c) (
        Int32, UInt32, CFArray, UInt32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> Unmanaged<CFArray>?

    private static func resolve<T>(_ names: [String], as type: T.Type) -> T? {
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        for name in names {
            if let address = dlsym(handle, name) { return unsafeBitCast(address, to: T.self) }
        }
        return nil
    }

    private static let number = resolve(["_AXUIElementGetWindow"], as: NumberFn.self)
    private static let remote = resolve(["_AXUIElementCreateWithRemoteToken"], as: RemoteFn.self)
    private static let connection = resolve(["SLSMainConnectionID", "CGSMainConnectionID"], as: ConnectionFn.self)
    private static let displays = resolve(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"], as: DisplaysFn.self)
    private static let windows = resolve(["SLSCopyWindowsWithOptionsAndTags", "CGSCopyWindowsWithOptionsAndTags"], as: WindowsFn.self)

    static var supported: Bool {
        number != nil && remote != nil && connection != nil && displays != nil && windows != nil
    }

    static func id(_ element: AXUIElement) -> CGWindowID? {
        var result: CGWindowID = 0
        guard number?(element, &result) == .success, result != 0 else { return nil }
        return result
    }

    struct Inventory {
        let count: Int
        let ids: Set<CGWindowID>
        let elsewhere: Set<CGWindowID>
    }

    static func inventory() -> Inventory? {
        guard let cid = connection?(), let displays, let windows,
              let monitors = displays(cid)?.takeRetainedValue() as? [[String: Any]] else { return nil }
        func spaceID(_ space: [String: Any]) -> NSNumber? {
            (space["id64"] ?? space["ManagedSpaceID"] ?? space["wsid"]) as? NSNumber
        }
        let all = monitors.flatMap { ($0["Spaces"] as? [[String: Any]] ?? []).compactMap(spaceID) }
        let active = monitors.compactMap { ($0["Current Space"] as? [String: Any]).flatMap(spaceID) }
        guard !all.isEmpty else { return nil }
        func list(_ spaces: [NSNumber]) -> Set<CGWindowID> {
            guard !spaces.isEmpty else { return [] }
            var included: UInt64 = 0, excluded: UInt64 = 0
            let values = windows(cid, 0, spaces as CFArray, 0x7, &included, &excluded)?.takeRetainedValue()
            return Set((values as? [NSNumber] ?? []).map(\.uint32Value))
        }
        let ids = list(all)
        let elsewhere = active.isEmpty ? [] : ids.subtracting(list(active))
        return Inventory(count: Set(all).count, ids: ids, elsewhere: elsewhere)
    }

    /// kAXWindows can omit windows from inactive desktops. Resolve just the missing
    /// IDs for this app. An AX child can report the same ID, so require a window root.
    static func resolveMissing(pid: pid_t, ids: Set<CGWindowID>, cursor: inout UInt64,
                               budget: Duration) -> [CGWindowID: AXUIElement] {
        guard let remote, number != nil, !ids.isEmpty else { return [:] }
        let deadline = ContinuousClock.now + budget
        var results = [CGWindowID: AXUIElement]()
        var token = Data(count: 20)
        withUnsafeBytes(of: pid.littleEndian) { token.replaceSubrange(0..<4, with: $0) }
        withUnsafeBytes(of: UInt32(0x636f636f).littleEndian) { token.replaceSubrange(8..<12, with: $0) }
        while ContinuousClock.now < deadline, results.count < ids.count {
            withUnsafeBytes(of: cursor.littleEndian) { token.replaceSubrange(12..<20, with: $0) }
            cursor &+= 1
            guard let item = remote(token as CFData)?.takeRetainedValue() else { break }
            AXUIElementSetMessagingTimeout(item, 0.035)
            guard let key = id(item), ids.contains(key), results[key] == nil,
                  AX.string(item, kAXRoleAttribute) == kAXWindowRole else { continue }
            results[key] = item
        }
        return results
    }
}
