import CoreGraphics
import Foundation
import Testing
@testable import TabuleCore

@Suite("Keyboard shortcuts")
struct KeyboardTests {
    @Test func quickSwitch() {
        var keyboard = Keyboard()
        #expect(keyboard.handle(KeyInput(48, .down)) == KeyResult(true, [.start(reverse: false)]))
        #expect(keyboard.handle(KeyInput(48, .up)).consume)
        #expect(keyboard.handle(KeyInput(55, .flags, command: false)) == KeyResult(false, [.commit]))
        #expect(!keyboard.switching)
    }

    @Test func shiftMovesOnPressAndNeverOnRelease() {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        for code: UInt16 in [56, 60, 56] {
            #expect(kb.handle(KeyInput(code, .flags, shift: true)) == KeyResult(false, [.move(.previous)]))
            #expect(kb.handle(KeyInput(code, .flags)).intents.isEmpty)
        }
        #expect(kb.handle(KeyInput(48, .down)).intents == [.move(.next)])
        #expect(kb.handle(KeyInput(56, .flags, shift: true)).intents == [.move(.previous)])
        #expect(kb.handle(KeyInput(55, .flags, command: false, shift: true)).intents == [.commit])
        #expect(kb.handle(KeyInput(56, .flags, command: false)).intents.isEmpty)
    }

    @Test func shiftTabDoesNotMoveTwice() {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        _ = kb.handle(KeyInput(48, .up))
        #expect(kb.handle(KeyInput(60, .flags, shift: true)).intents == [.move(.previous)])
        #expect(kb.handle(KeyInput(48, .down, shift: true)) == KeyResult(true))
        #expect(kb.handle(KeyInput(48, .up, shift: true)) == KeyResult(true))
        #expect(kb.handle(KeyInput(48, .down, shift: true)).intents == [.move(.previous)])
        #expect(kb.handle(KeyInput(48, .down, shift: true, repeated: true)) == KeyResult(true))
        #expect(kb.repeatDirection == .previous)
        #expect(kb.handle(KeyInput(60, .flags)).intents.isEmpty)
        #expect(kb.handle(KeyInput(48, .down)).intents == [.move(.next)])
    }

    @Test func shiftHeldWhenOpening() {
        var kb = Keyboard()
        #expect(kb.handle(KeyInput(56, .flags, shift: true)).intents.isEmpty)
        #expect(kb.handle(KeyInput(48, .down, shift: true)).intents == [.start(reverse: true)])
        #expect(kb.handle(KeyInput(48, .down, shift: true)).intents == [.move(.previous)])
        #expect(kb.handle(KeyInput(56, .flags)).intents.isEmpty)
    }

    @Test func freshTabAfterHoldingShiftIsNotPartOfOriginalChord() {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        _ = kb.handle(KeyInput(48, .up))
        _ = kb.handle(KeyInput(56, .flags, shift: true))
        kb.beginRepeating()
        #expect(kb.handle(KeyInput(48, .down, shift: true)).intents == [.move(.previous)])
    }

    @Test func tabHoldIgnoresSystemRepeat() {
        var kb = Keyboard()
        #expect(kb.handle(KeyInput(48, .down)).intents == [.start(reverse: false)])
        #expect(kb.repeatDirection == .next)
        for _ in 0..<20 {
            #expect(kb.handle(KeyInput(48, .down, repeated: true)) == KeyResult(true))
        }
        #expect(kb.repeatDirection == .next)
        #expect(kb.handle(KeyInput(48, .up)).consume)
        #expect(kb.repeatDirection == nil)
        #expect(kb.switching)
        #expect(kb.handle(KeyInput(48, .down)).intents == [.move(.next)])
        #expect(kb.repeatDirection == .next)
        #expect(kb.handle(KeyInput(55, .flags, command: false)).intents == [.commit])
        #expect(kb.repeatDirection == nil)
        #expect(kb.handle(KeyInput(48, .down, command: false, repeated: true)) == KeyResult(true))
        #expect(kb.handle(KeyInput(48, .up, command: false)).consume)
        #expect(!kb.handle(KeyInput(48, .down, command: false, repeated: true)).consume)
    }

    @Test(arguments: [UInt16(56), UInt16(60)])
    func shiftHoldAndDirectionChanges(_ shift: UInt16) {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        _ = kb.handle(KeyInput(48, .up))
        #expect(kb.handle(KeyInput(shift, .flags, shift: true)).intents == [.move(.previous)])
        #expect(kb.repeatDirection == .previous)
        #expect(kb.handle(KeyInput(shift, .flags)).intents.isEmpty)
        #expect(kb.repeatDirection == nil)
        _ = kb.handle(KeyInput(48, .down))
        _ = kb.handle(KeyInput(shift, .flags, shift: true))
        #expect(kb.repeatDirection == .previous)
        _ = kb.handle(KeyInput(shift, .flags))
        #expect(kb.repeatDirection == .next)
        _ = kb.handle(KeyInput(shift, .flags, shift: true))
        _ = kb.handle(KeyInput(48, .up, shift: true))
        #expect(kb.repeatDirection == .previous)
        _ = kb.handle(KeyInput(55, .flags, command: false, shift: true))
        #expect(kb.repeatDirection == nil)
    }

    @Test(arguments: [UInt16(53), 36, 13, 46, 8])
    func endingSessionStopsRepeat(_ code: UInt16) {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        _ = kb.handle(KeyInput(code, .down))
        #expect(!kb.switching)
        #expect(kb.repeatDirection == nil)
    }

    @Test func quitKeepsSwitchingUntilCommandRelease() {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        #expect(kb.handle(KeyInput(12, .down)) == KeyResult(true, [.act(.quit)]))
        #expect(kb.switching)
        #expect(kb.repeatDirection == nil)
        #expect(kb.handle(KeyInput(48, .up)) == KeyResult(true))
        #expect(kb.handle(KeyInput(12, .down, repeated: true)) == KeyResult(true))
        #expect(kb.handle(KeyInput(12, .down)) == KeyResult(true))
        #expect(kb.handle(KeyInput(12, .up)) == KeyResult(true))
        #expect(kb.handle(KeyInput(48, .down)) == KeyResult(true, [.move(.next)]))
        #expect(kb.handle(KeyInput(48, .up)) == KeyResult(true))
        #expect(kb.handle(KeyInput(56, .flags, shift: true)).intents == [.move(.previous)])
        #expect(kb.handle(KeyInput(56, .flags)).intents.isEmpty)
        #expect(kb.handle(KeyInput(12, .down)) == KeyResult(true, [.act(.quit)]))
        #expect(kb.handle(KeyInput(55, .flags, command: false)) == KeyResult(false, [.commit]))
        #expect(!kb.switching)
        #expect(kb.handle(KeyInput(12, .down, command: false, repeated: true)) == KeyResult(true))
        #expect(kb.handle(KeyInput(12, .up, command: false)) == KeyResult(true))
        #expect(kb.handle(KeyInput(12, .down)) == KeyResult(false))
    }

    @Test func escapeAfterQuitCancelsWithoutCommitting() {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        _ = kb.handle(KeyInput(12, .down))
        #expect(kb.handle(KeyInput(53, .down)) == KeyResult(true, [.cancel]))
        #expect(!kb.switching)
        #expect(kb.handle(KeyInput(55, .flags, command: false)).intents.isEmpty)
    }

    @Test func reverseStartAndCancel() {
        var kb = Keyboard()
        #expect(kb.handle(KeyInput(48, .down, shift: true)).intents == [.start(reverse: true)])
        #expect(kb.handle(KeyInput(56, .flags)).intents.isEmpty)
        #expect(kb.handle(KeyInput(53, .down)).intents == [.cancel])
        #expect(kb.handle(KeyInput(55, .flags, command: false)).intents.isEmpty)
        #expect(kb.handle(KeyInput(53, .up, command: false)).consume)
    }

    @Test func passThrough() {
        var kb = Keyboard()
        for key in [KeyInput(48, .down, command: false), KeyInput(48, .down, otherModifier: true),
                    KeyInput(13, .down), KeyInput(12, .down), KeyInput(4, .down)] {
            #expect(kb.handle(key) == KeyResult(false))
        }
        _ = kb.handle(KeyInput(48, .down))
        #expect(kb.handle(KeyInput(8, .down)) == KeyResult(false, [.cancel]))
    }

    @Test func navigation() {
        var kb = Keyboard()
        _ = kb.handle(KeyInput(48, .down))
        let keys: [UInt16: Direction] = [4: .previous, 37: .next, 38: .down, 40: .up,
                                         123: .previous, 124: .next, 125: .down, 126: .up]
        for (code, direction) in keys {
            #expect(kb.handle(KeyInput(code, .down)) == KeyResult(true, [.move(direction)]))
        }
    }

    @Test func actionsNeverRepeat() {
        let keys: [UInt16: WindowAction] = [12: .quit, 13: .close, 46: .minimize]
        for (code, action) in keys {
            var kb = Keyboard()
            _ = kb.handle(KeyInput(48, .down))
            #expect(kb.handle(KeyInput(code, .down)) == KeyResult(true, [.act(action)]))
            kb.finish()
            #expect(kb.handle(KeyInput(code, .down, repeated: true)) == KeyResult(true))
            #expect(kb.handle(KeyInput(55, .flags, command: false)).intents.isEmpty)
        }
    }
}

@Suite("Switcher layout")
struct GridTests {
    @Test func reference() {
        let widths = [219, 312, 288, 169, 156, 155, 190, 153, 156, 190, 190]
        let grid = Grid(sizes: widths.map { CGSize(width: $0, height: 196) },
                        screen: CGSize(width: 1792, height: 1120))
        #expect(grid.rows == [0..<7, 7..<11])
        #expect(grid.previewHeight == 196)
        #expect(grid.frames[0].width == 243)
        #expect(grid.move(from: 0, .previous) == 10)
        #expect(grid.move(from: 10, .next) == 0)
        #expect(grid.move(from: 0, .down) == 7)
        #expect(grid.move(from: 6, .up) == 10)
        #expect(abs(grid.frames[7].minX - (grid.size.width - grid.frames[10].maxX)) <= 1)
    }

    @Test(arguments: [1, 2, 8, 24, 90, 250])
    func crowded(_ count: Int) {
        let sizes = (0..<count).map { CGSize(width: ($0 % 12) * 125 + 50, height: 600) }
        let screen = CGSize(width: 1280, height: 800)
        let grid = Grid(sizes: sizes, screen: screen)
        #expect(grid.viewport.width <= screen.width && grid.viewport.height <= screen.height)
        #expect(grid.frames.count == count)
        #expect(grid.move(from: 0, .previous, repeating: true) == 0)
        #expect(grid.move(from: count - 1, .next, repeating: true) == count - 1)
        #expect(grid.move(from: 0, .previous) == count - 1)
        #expect(grid.move(from: count - 1, .next) == 0)
        var offset: CGFloat = 0
        for (i, rect) in grid.frames.enumerated() {
            offset = grid.scrollOffset(for: i, current: offset)
            #expect(rect.minY >= offset && rect.maxY <= grid.viewport.height + offset)
            if i > 0 { #expect(!rect.intersects(grid.frames[i - 1])) }
        }
    }
}

@Test(arguments: ["Document", "Café menu ☕"])
func identicalTitlesStaySeparate(_ title: String) {
    var history = History()
    let items = [WindowKey(100, 8), WindowKey(100, 9), WindowKey(200, 17)].map {
        WindowInfo(id: $0, title: title, size: CGSize(width: 800, height: 600))
    }
    let a = items[0].id, b = items[1].id, c = items[2].id
    let first = history.ordered(items + items, active: b)
    #expect(first.map(\.id) == [b, a, c])
    let next = history.ordered(items, active: c)
    #expect(next.map(\.id) == [c, b, a])
    let back = history.ordered(items, active: b)
    #expect(back.map(\.id) == [b, c, a])
    let empty = history.ordered([], active: c)
    #expect(empty.isEmpty)
}
