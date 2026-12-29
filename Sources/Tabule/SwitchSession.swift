import Foundation
import TabuleCore

struct SwitchSession {
    private(set) var windows: [WindowInfo]
    var selected: Int

    init(_ windows: [WindowInfo], reverse: Bool, active: WindowKey?) {
        self.windows = windows
        selected = reverse ? max(0, windows.count - 1) : (windows.count > 1 && windows.first?.id == active ? 1 : 0)
    }

    var target: WindowKey? {
        windows.indices.contains(selected) ? windows[selected].id : nil
    }

    mutating func select(_ id: WindowKey) -> Int? {
        guard let index = windows.firstIndex(where: { $0.id == id }) else { return nil }
        selected = index
        return index
    }

    /// Keep surviving cards in place even when quitting changes the frontmost app.
    /// If the selection disappears, prefer its next surviving neighbor, then the previous one.
    mutating func update(_ catalog: [WindowInfo]) -> Bool {
        var remaining = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        var retained = [WindowInfo]()
        var before = 0
        for (index, window) in windows.enumerated() {
            guard let current = remaining.removeValue(forKey: window.id) else { continue }
            if index < selected { before += 1 }
            retained.append(current)
        }
        let next = min(before, max(0, retained.count - 1))
        retained += catalog.filter { remaining[$0.id] != nil }
        guard retained != windows else { return false }
        windows = retained
        selected = next
        return true
    }
}

/// A successful terminate() only means the request was sent. Keep the app out
/// of the switcher until a fresh scan can pick up a canceled quit or save dialog.
struct PendingQuits {
    static let gracePeriod: Duration = .seconds(1)
    private var deadlines = [pid_t: ContinuousClock.Instant]()

    mutating func request(_ key: WindowKey, in catalog: [WindowInfo], now: ContinuousClock.Instant = .now,
                          terminate: (pid_t) -> Bool) -> Bool {
        guard key.pid > 0, key.pid != getpid(), deadlines[key.pid] == nil,
              catalog.contains(where: { $0.id == key }), terminate(key.pid) else { return false }
        deadlines[key.pid] = now + Self.gracePeriod
        return true
    }

    mutating func filter(_ windows: [WindowInfo], scanStarted: ContinuousClock.Instant) -> [WindowInfo] {
        // A slow scan started before Q may complete even after the grace period.
        deadlines = deadlines.filter { $0.value > scanStarted }
        return windows.filter { deadlines[$0.id.pid] == nil }
    }
}
