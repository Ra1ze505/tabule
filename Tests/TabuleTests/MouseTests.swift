import AppKit
import TabuleCore
import Testing
@testable import Tabule

/// Keep all events local to an offscreen panel. Never move the system pointer or install a tap.
@Suite("Mouse selection")
@MainActor
struct MouseTests {
    private final class TestPanel: NSPanel {
        let canvas = CardCanvas()
        var pointer = NSPoint.zero
        override var mouseLocationOutsideOfEventStream: NSPoint { pointer }

        func center(_ index: Int) -> NSPoint {
            let frame = canvas.grid.frames[index]
            return NSPoint(x: frame.midX, y: canvas.bounds.height - frame.midY + canvas.offset)
        }
    }

    private func testPanel(_ previewSize: PreviewSize = .large, count: Int = 40) -> TestPanel {
        _ = NSApplication.shared
        let size = CGSize(width: 800, height: 600)
        let grid = Grid(sizes: Array(repeating: size, count: count), screen: size, previewSize: previewSize)
        let panel = TestPanel(contentRect: CGRect(origin: CGPoint(x: -1600, y: -900), size: grid.viewport),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.contentView = panel.canvas
        panel.canvas.grid = grid
        panel.canvas.cards = grid.frames.indices.map {
            Card(info: WindowInfo(id: WindowKey(1, UInt32($0)), title: "Test", size: size), icon: nil, preview: nil)
        }
        return panel
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint,
                       time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: .command, timestamp: time,
                           windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)!
    }

    private final class Scroll: NSEvent {
        var point = NSPoint.zero
        var delta: CGFloat = 0
        var precise = true
        var momentum: NSEvent.Phase = []
        override var locationInWindow: NSPoint { point }
        override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
        override var scrollingDeltaY: CGFloat { delta }
        override var hasPreciseScrollingDeltas: Bool { precise }
        override var momentumPhase: NSEvent.Phase { momentum }
    }

    @Test func nonactivatingPanelTracksWhileInactive() throws {
        _ = NSApplication.shared
        let panel = SwitchPanel()
        let canvas = panel.canvas
        let window = try #require(canvas.window as? NSPanel)
        #expect(window.styleMask.contains(.nonactivatingPanel))
        #expect(window.becomesKeyOnlyIfNeeded && !canvas.needsPanelToBecomeKey)
        #expect(!window.ignoresMouseEvents && window.acceptsMouseMovedEvents)
        #expect(canvas.acceptsFirstMouse(for: nil))
        #expect(canvas.trackingAreas.contains { $0.options.isSuperset(of: [.activeAlways, .inVisibleRect, .mouseMoved]) })
    }

    @Test func onlyMovementTakesOverFromKeyboard() {
        let panel = testPanel()
        let canvas = panel.canvas
        var hovered = [Int]()
        canvas.onPick = { index, commit in
            #expect(!commit)
            hovered.append(index)
        }
        panel.pointer = panel.center(0)
        canvas.select(1)
        canvas.mouseMoved(with: mouse(.mouseMoved, at: panel.pointer))
        #expect(canvas.selected == 1)
        panel.pointer.x += 1
        canvas.mouseMoved(with: mouse(.mouseMoved, at: panel.pointer))
        #expect(canvas.selected == 0)
        canvas.select(canvas.grid.move(from: canvas.selected, .next))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: panel.pointer))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: panel.center(2), time: 0))
        #expect(canvas.selected == 1)
        canvas.mouseMoved(with: mouse(.mouseMoved, at: panel.center(2)))
        #expect(hovered == [0, 2])
    }

    @Test func clickUsesItsOwnPositionAndIgnoresBlankSpace() {
        let panel = testPanel()
        let canvas = panel.canvas
        canvas.select(1)
        var clicks = [Int]()
        canvas.onPick = { index, commit in
            #expect(commit)
            clicks.append(index)
        }
        let first = canvas.grid.frames[0]
        let gap = NSPoint(x: first.midX, y: canvas.bounds.height - first.maxY - 0.5)
        for point in [NSPoint(x: 2, y: panel.center(0).y), gap, panel.center(39)] {
            canvas.mouseDown(with: mouse(.leftMouseDown, at: point))
        }
        canvas.mouseDown(with: mouse(.leftMouseDown, at: panel.center(3), time: 0))
        #expect(clicks.isEmpty && canvas.selected == 1)
        canvas.mouseDown(with: mouse(.leftMouseDown, at: panel.center(3)))
        #expect(clicks == [3])
        canvas.cards.removeAll()
        canvas.mouseDown(with: mouse(.leftMouseDown, at: panel.center(0)))
        #expect(clicks == [3])
    }

    @Test(arguments: PreviewSize.allCases)
    func hoverAndClickOnClippedRowAfterKeyboardScroll(_ size: PreviewSize) throws {
        let panel = testPanel(size, count: 80)
        let canvas = panel.canvas
        let last = canvas.cards.count - 1
        canvas.select(last)
        #expect(canvas.offset > 0)
        // Keyboard navigation aligns the rows. A trackpad can leave one partly visible.
        let scroll = Scroll()
        scroll.delta = canvas.grid.frames[0].height * 0.75
        canvas.scrollWheel(with: scroll)
        let offset = canvas.offset
        let top = offset + canvas.grid.inset
        let index = try #require(canvas.grid.frames.firstIndex { $0.minY < top && $0.midY > top })
        let point = panel.center(index)
        var hovered: Int?
        var clicked: Int?
        canvas.onPick = { index, commit in
            if commit { clicked = index } else { hovered = index }
        }
        let clipped = NSPoint(x: point.x, y: canvas.bounds.height - canvas.grid.inset + 2)
        canvas.mouseMoved(with: mouse(.mouseMoved, at: clipped))
        canvas.mouseDown(with: mouse(.leftMouseDown, at: clipped))
        #expect(hovered == nil && clicked == nil && canvas.selected == last)
        canvas.mouseMoved(with: mouse(.mouseMoved, at: point))
        #expect(hovered == index && canvas.selected == index && canvas.offset == offset)
        canvas.mouseDown(with: mouse(.leftMouseDown, at: point))
        #expect(clicked == index)
    }

    @Test func scrollingHitsVisibleCardsWithoutSnapping() {
        let panel = testPanel()
        let canvas = panel.canvas
        canvas.select(0)
        let scroll = Scroll()
        scroll.point = panel.center(1)
        scroll.delta = -40.5
        canvas.scrollWheel(with: scroll)
        #expect(canvas.offset == 40.5)
        #expect(canvas.selected == 1)
        scroll.precise = false
        scroll.delta = -1
        canvas.scrollWheel(with: scroll)
        #expect(canvas.offset == 72.5)
        scroll.delta = -1000
        canvas.scrollWheel(with: scroll)
        #expect(canvas.offset == canvas.grid.size.height - canvas.grid.viewport.height)
        var clicked: Int?
        canvas.onPick = { index, commit in if commit { clicked = index } }
        canvas.mouseDown(with: mouse(.leftMouseDown, at: panel.center(39)))
        #expect(clicked == 39)
        scroll.delta = 1000
        canvas.scrollWheel(with: scroll)
        #expect(canvas.offset == 0)
        canvas.select(0)
        scroll.delta = -1
        scroll.momentum = .changed
        canvas.scrollWheel(with: scroll)
        #expect(canvas.offset == 0 && canvas.selected == 0)
    }

    @Test func clickCommitsOnceAndPreservesTabKeyUp() async {
        let tap = KeyboardTap()
        defer { tap.stop() }
        var intents = [Intent]()
        tap.onIntent = { intents.append($0) }
        _ = tap.handle(KeyInput(48, .down))
        await drainIntents()
        tap.commitSelection()
        #expect(!tap.switching)
        #expect(intents == [.start(reverse: false), .commit])
        #expect(tap.handle(KeyInput(48, .up)))
        _ = tap.handle(KeyInput(55, .flags, command: false))
        await drainIntents()
        #expect(intents == [.start(reverse: false), .commit])
    }

    @Test func escapeBeatsLateClickEvenBeforeDismissal() async {
        let tap = KeyboardTap()
        defer { tap.stop() }
        var intents = [Intent]()
        tap.onIntent = { intents.append($0) }
        _ = tap.handle(KeyInput(48, .down))
        await drainIntents()
        _ = tap.handle(KeyInput(53, .down))
        tap.commitSelection()
        _ = tap.handle(KeyInput(55, .flags, command: false))
        await drainIntents()
        #expect(intents == [.start(reverse: false), .cancel])
    }

    private func drainIntents() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}
