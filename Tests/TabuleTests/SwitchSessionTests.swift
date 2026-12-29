import Foundation
import TabuleCore
import Testing
@testable import Tabule

@Suite("Quit during window switching")
struct SwitchSessionTests {
    private func window(_ pid: pid_t, _ number: UInt32) -> WindowInfo {
        WindowInfo(id: WindowKey(pid, number), title: "Document", size: CGSize(width: 800, height: 600))
    }

    @Test func pointerSelectionTracksIdentityAcrossQuit() {
        let a = window(1_000_001, 1), b = window(1_000_002, 2)
        let otherB = window(b.id.pid, 3), c = window(1_000_003, 4)
        var session = SwitchSession([a, b, otherB, c], reverse: false, active: a.id)
        let clicked = session.windows[3].id
        _ = session.update([a, c])
        let gone = session.select(b.id)
        #expect(gone == nil)
        #expect(session.target == c.id)
        _ = session.select(a.id)
        let index = session.select(clicked)
        #expect(index == 1)
        #expect(session.target == clicked)
    }

    @Test @MainActor func queuedQuitPrecedesRefreshAndIsDeliveredOnlyOnce() async {
        let a = window(1_000_001, 1), b = window(1_000_002, 2), c = window(1_000_003, 3)
        let tap = KeyboardTap()
        defer { tap.stop() }
        var session: SwitchSession?
        var requests = [WindowKey]()
        var committed: WindowKey?
        tap.onIntent = { intent in
            switch intent {
            case .start(let reverse): session = SwitchSession([a, b, c], reverse: reverse, active: a.id)
            case .act(.quit):
                if let target = session?.target { requests.append(target) }
            case .commit: committed = session?.target
            default: break
            }
        }
        _ = tap.handle(KeyInput(48, .down))
        _ = tap.handle(KeyInput(48, .up))
        _ = tap.handle(KeyInput(12, .down))
        _ = tap.handle(KeyInput(12, .down, repeated: true))
        #expect(requests.isEmpty)
        tap.deliverPendingIntents()
        _ = session?.update([a, c])
        _ = tap.handle(KeyInput(55, .flags, command: false))
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(requests == [b.id])
        #expect(committed == c.id)
    }

    @Test func successiveQuitsSkipEveryWindowOfTheRequestedApp() throws {
        let a = window(1_000_001, 1), b = window(1_000_002, 2), c = window(1_000_003, 3)
        let otherB = window(b.id.pid, 4), lastB = window(b.id.pid, 5)
        let catalog = [otherB, a, b, lastB, c]
        var session = SwitchSession(catalog, reverse: false, active: nil)
        session.selected = 2
        var quits = PendingQuits()
        var requests = [pid_t]()
        let now = ContinuousClock.now
        for expected in [b, c, a] {
            let key = try #require(session.target)
            #expect(key == expected.id)
            let accepted = quits.request(key, in: catalog, now: now) { requests.append($0); return true }
            #expect(accepted)
            let changed = session.update(quits.filter(catalog, scanStarted: now))
            #expect(changed)
            #expect(!session.windows.contains { $0.id.pid == key.pid })
        }
        #expect(requests == [b.id.pid, c.id.pid, a.id.pid])
        #expect(session.windows.isEmpty)
        #expect(session.target == nil)
    }

    @Test func refreshPreservesSelectionAndOrderWhileUpdatingCards() {
        let a = window(1_000_001, 1), b = window(1_000_002, 2)
        let c = window(1_000_003, 3), d = window(1_000_004, 4)
        var session = SwitchSession([a, b, c], reverse: false, active: a.id)
        #expect(session.target == b.id)
        let changed = session.update([c, a, b])
        #expect(!changed)
        var updatedB = b
        updatedB.title = "Renamed"
        _ = session.update([d, c, updatedB])
        #expect(session.windows == [updatedB, c, d])
        #expect(session.target == b.id)
        #expect(session.selected == 0)
        _ = session.update([d, c])
        #expect(session.target == c.id)
    }

    @Test func staleScansCannotUndoQuitAndCanceledQuitCanReturn() {
        let a = window(1_000_001, 1), b = window(1_000_002, 2)
        let dialog = window(b.id.pid, 3)
        var session = SwitchSession([a, b], reverse: true, active: nil)
        var quits = PendingQuits()
        let now = ContinuousClock.now
        let accepted = quits.request(b.id, in: [a, b], now: now) { _ in true }
        #expect(accepted)
        _ = session.update(quits.filter([a, b], scanStarted: now - .seconds(2)))
        #expect(session.target == a.id)
        _ = session.update(quits.filter([dialog, b, a], scanStarted: now))
        #expect(session.windows == [a])
        _ = session.update(quits.filter([dialog, b, a], scanStarted: now + PendingQuits.gracePeriod))
        #expect(session.windows == [a, dialog, b])
        #expect(session.target == a.id)
    }

    @Test func emptySessionCanRecoverIfTheLastAppStaysOpen() {
        let a = window(1_000_001, 1)
        var session = SwitchSession([a], reverse: false, active: a.id)
        #expect(session.target == a.id)
        _ = session.update([])
        #expect(session.target == nil)
        let changed = session.update([])
        #expect(!changed)
        _ = session.update([a])
        #expect(session.target == a.id)
    }

    @Test func refusalKeepsCardsAndOnlyValidTargetsReceiveRequests() {
        let a = window(1_000_001, 1), b = window(a.id.pid, 2), own = window(getpid(), 3)
        let catalog = [a, b, own]
        var quits = PendingQuits()
        var requests = [pid_t]()
        let now = ContinuousClock.now
        let refused = quits.request(a.id, in: catalog, now: now) { requests.append($0); return false }
        #expect(!refused)
        #expect(quits.filter(catalog, scanStarted: now) == catalog)
        let accepted = quits.request(a.id, in: catalog, now: now) { requests.append($0); return true }
        #expect(accepted)
        for key in [own.id, b.id, WindowKey(1_000_004, 1)] {
            let sent = quits.request(key, in: catalog, now: now) { requests.append($0); return true }
            #expect(!sent)
        }
        #expect(requests == [a.id.pid, a.id.pid])
    }
}
