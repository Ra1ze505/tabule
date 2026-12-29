import CoreGraphics
import Foundation

public struct WindowKey: Hashable, Sendable {
    public let pid: Int32
    public let number: UInt32

    public init(_ pid: Int32, _ number: UInt32) {
        self.pid = pid
        self.number = number
    }
}

public struct WindowInfo: Equatable, Sendable, Identifiable {
    public let id: WindowKey
    public var title: String
    public var size: CGSize
    public var minimized: Bool
    public var hidden: Bool
    public var visible: Bool

    public init(id: WindowKey, title: String, size: CGSize, minimized: Bool = false,
                hidden: Bool = false, visible: Bool = true) {
        self.id = id
        self.title = title
        self.size = size
        self.minimized = minimized
        self.hidden = hidden
        self.visible = visible
    }
}

public struct History {
    private var recent = [WindowKey]()
    public init() {}

    public mutating func focus(_ id: WindowKey) {
        guard recent.first != id else { return }
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
    }

    /// The server supplies front-to-back order for windows we haven't focused yet.
    public mutating func ordered(_ windows: [WindowInfo], active: WindowKey?) -> [WindowInfo] {
        let keys = Set(windows.map(\.id))
        recent.removeAll { !keys.contains($0) }
        if let active, keys.contains(active) { focus(active) }
        var seen = Set<WindowKey>()
        let unique = windows.filter { seen.insert($0.id).inserted }
        let byKey = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, $0) })
        let known = Set(recent)
        return recent.compactMap { byKey[$0] } + unique.filter { !known.contains($0.id) }
    }
}
