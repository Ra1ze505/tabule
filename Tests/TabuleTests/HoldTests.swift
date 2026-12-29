import CoreGraphics
import TabuleCore
import Testing
@testable import Tabule

/// Feed the same event handler as the CGEvent tap, without installing a
/// system-wide hook or requiring permissions on a test machine.
@Suite("Key repeat")
@MainActor
struct HoldTests {
    private func testTap() -> KeyboardTap {
        KeyboardTap { KeyRepeatTiming(initialTicks: 15, intervalTicks: 2) }
    }

    @Test("Navigation follows physical keys on US and Russian layouts")
    func layoutIndependentNavigation() async throws {
        let tap = testTap()
        defer { tap.stop() }
        var intents = [Intent]()
        tap.onIntent = { intents.append($0) }
        _ = tap.handle(KeyInput(48, .down))
        _ = tap.handle(KeyInput(48, .up))

        // The H key produces Latin h or Cyrillic er depending on the input source.
        for character: UniChar in [0x0068, 0x0440] {
            let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: true))
            event.flags = .maskCommand
            var value = character
            event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            #expect(tap.receive(.keyDown, event))
            #expect(tap.receive(.keyUp, event))
        }
        try await waitFor { intents.count >= 3 }
        #expect(intents == [.start(reverse: false), .move(.previous), .move(.previous)])
    }

    @Test func systemTickConversion() {
        let fast = KeyRepeatTiming(initialTicks: 15, intervalTicks: 2)
        #expect(fast.delay == .milliseconds(250))
        #expect(fast.interval == .seconds(1.0 / 30))
        let fallback = KeyRepeatTiming(initialTicks: nil, intervalTicks: nil)
        #expect(fallback.delay == .seconds(25.0 / 60))
        #expect(fallback.interval == .milliseconds(100))
        #expect(KeyRepeatTiming(initialTicks: 0, intervalTicks: 0).interval > .zero)
    }

    @Test func readsSpeedForEachHold() async throws {
        var readings = 0
        let tap = KeyboardTap {
            readings += 1
            return KeyRepeatTiming(initialTicks: readings == 1 ? 600 : 3, intervalTicks: 2)
        }
        defer { tap.stop() }
        var steps = [Direction]()
        tap.onRepeat = { steps.append($0); return false }
        _ = tap.handle(KeyInput(48, .down))
        try await waitFor { readings == 1 }
        _ = tap.handle(KeyInput(48, .up))
        _ = tap.handle(KeyInput(56, .flags, shift: true))
        try await waitFor { steps == [.previous] }
        #expect(readings == 2)
    }

    @Test func stopsAtBothEndsAndManualPressWraps() async throws {
        let grid = Grid(sizes: Array(repeating: CGSize(width: 800, height: 600), count: 5),
                        screen: CGSize(width: 800, height: 640))
        let tap = testTap()
        defer { tap.stop() }
        var index = 0
        var path = [Int]()
        var attempts = 0
        tap.onIntent = { action in
            switch action {
            case .start: index = 1
            case .move(let direction): index = grid.move(from: index, direction)
            default: return
            }
            path.append(index)
        }
        tap.onRepeat = { direction in
            attempts += 1
            let next = grid.move(from: index, direction, repeating: true)
            guard next != index else { return false }
            index = next
            path.append(index)
            return true
        }

        _ = tap.handle(KeyInput(48, .down))
        try await waitFor { attempts == 4 }
        try await Task.sleep(for: .milliseconds(210))
        #expect(path == [1, 2, 3, 4])
        #expect(attempts == 4)
        _ = tap.handle(KeyInput(48, .up))
        _ = tap.handle(KeyInput(56, .flags, shift: true))
        try await waitFor { attempts == 8 }
        try await Task.sleep(for: .milliseconds(210))
        #expect(path == [1, 2, 3, 4, 3, 2, 1, 0])
        #expect(attempts == 8)
        _ = tap.handle(KeyInput(56, .flags))
        _ = tap.handle(KeyInput(56, .flags, shift: true))
        _ = tap.handle(KeyInput(56, .flags))
        _ = tap.handle(KeyInput(48, .down))
        _ = tap.handle(KeyInput(48, .up))
        try await waitFor { path.count == 10 }
        #expect(Array(path.suffix(2)) == [4, 0])
    }

    @Test func releasingKeysStopsTimer() async throws {
        let tap = testTap()
        defer { tap.stop() }
        var steps = [Direction]()
        tap.onRepeat = { steps.append($0); return true }
        _ = tap.handle(KeyInput(48, .down))
        try await waitFor { !steps.isEmpty }
        _ = tap.handle(KeyInput(48, .up))
        let afterTab = steps
        #expect(afterTab.allSatisfy { $0 == .next })
        _ = tap.handle(KeyInput(60, .flags, shift: true))
        _ = tap.handle(KeyInput(60, .flags))
        try await Task.sleep(for: .milliseconds(450))
        #expect(steps == afterTab)
        _ = tap.handle(KeyInput(56, .flags, shift: true))
        try await waitFor { steps.last == .previous }
        _ = tap.handle(KeyInput(55, .flags, command: false, shift: true))
        let afterCommand = steps
        try await Task.sleep(for: .milliseconds(210))
        #expect(steps == afterCommand)
    }

    @Test func shiftReversesTabWithoutReleasingCommand() async throws {
        let tap = testTap()
        defer { tap.stop() }
        var directions = [Direction]()
        tap.onRepeat = { direction in
            directions.append(direction)
            return false // reached the edge, further ticks should stop
        }
        _ = tap.handle(KeyInput(48, .down))
        try await waitFor { directions.count == 1 }
        _ = tap.handle(KeyInput(56, .flags, shift: true))
        try await waitFor { directions.count == 2 }
        _ = tap.handle(KeyInput(56, .flags))
        try await waitFor { directions.count == 3 }
        _ = tap.handle(KeyInput(48, .up))
        #expect(directions == [.next, .previous, .next])
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        try #require(condition())
    }
}
