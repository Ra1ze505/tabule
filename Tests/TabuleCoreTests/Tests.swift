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
        #expect(grid.resolvedSize == .large)
        #expect(grid.rows == [0..<6, 6..<11])
        if #available(macOS 26, *) {
            #expect(grid.previewHeight == 221)
        } else {
            #expect(grid.previewHeight == 228)
        }
        #expect(grid.frames[0].width == 243)
        #expect(grid.move(from: 0, .previous) == 10)
        #expect(grid.move(from: 10, .next) == 0)
        #expect(grid.move(from: 0, .down) == 6)
        #expect(grid.move(from: 5, .up) == 10)
        #expect(abs(grid.frames[6].minX - (grid.size.width - grid.frames[10].maxX)) <= 1)
    }

    @Test func fixedSizesKeepTheirDensityWhenScrolling() {
        let windows = Array(repeating: CGSize(width: 1280, height: 800), count: 100)
        for screen in [CGSize(width: 1440, height: 900), CGSize(width: 900, height: 1440)] {
            var previous: CGFloat = 0
            for (size, rows) in [(PreviewSize.small, 5), (.medium, 4), (.large, 3)] {
                let grid = Grid(sizes: windows, screen: screen, previewSize: size)
                let single = Grid(sizes: [windows[0]], screen: screen, previewSize: size)
                #expect(grid.resolvedSize == size)
                #expect(grid.previewHeight > previous)
                #expect(grid.previewHeight == single.previewHeight)
                #expect(grid.frames[0].size == single.frames[0].size)
                #expect(grid.viewport.height <= screen.height * 0.8)
                #expect(grid.size.height > grid.viewport.height)
                let visibleRows = rows + (screen.height > screen.width ? 3 : 0)
                let last = grid.rows[visibleRows - 1].lowerBound
                #expect(grid.frames[last].maxY + grid.inset == grid.viewport.height)
                #expect(grid.scrollOffset(for: last, current: 0) == 0)
                let next = grid.move(from: last, .down)
                #expect(grid.rows[visibleRows].contains(next))
                let offset = grid.scrollOffset(for: next, current: 0)
                #expect(offset == grid.frames[grid.rows[1].lowerBound].minY - grid.inset)
                #expect(grid.scrollOffset(for: 0, current: offset) == 0)
                previous = grid.previewHeight
            }
        }
    }

    @Test func automaticSizeUsesActualRowBreaks() {
        let screen = CGSize(width: 1440, height: 900)
        let wide = CGSize(width: 1920, height: 1080)
        for (count, expected) in [(9, PreviewSize.large), (10, .medium), (20, .medium),
                                  (21, .small), (30, .small), (31, .small)] {
            let windows = Array(repeating: wide, count: count)
            let grid = Grid(sizes: windows, screen: screen, previewSize: .auto)
            let fixed = Grid(sizes: windows, screen: screen, previewSize: expected)
            #expect(grid.resolvedSize == expected)
            #expect(grid.frames == fixed.frames)
            #expect((grid.size.height > grid.viewport.height) == (count > 30))
        }
        let narrow = Array(repeating: CGSize(width: 400, height: 1000), count: 10)
        #expect(Grid(sizes: narrow, screen: screen, previewSize: .auto).resolvedSize == .large)
    }

    @Test func physicalWidthAndDisplayFallback() {
        let screen = CGSize(width: 3440, height: 1440)
        let windows = Array(repeating: CGSize(width: 100, height: 1600), count: 30)
        let normal = Grid(sizes: windows, screen: screen)
        let large = Grid(sizes: windows, screen: screen, physicalSize: CGSize(width: 800, height: 335))
        let tv = Grid(sizes: windows, screen: screen, physicalSize: CGSize(width: 1800, height: 754))
        #expect(normal.size.width <= screen.width * 0.9)
        #expect(large.size.width <= screen.width * 0.75)
        #expect(tv.size.width <= screen.width * 0.45)
        #expect(normal.size.width > large.size.width && large.size.width > tv.size.width)
        for invalid in [CGSize.zero, CGSize(width: 1000, height: 1000)] {
            #expect(Grid(sizes: windows, screen: screen, physicalSize: invalid).frames == normal.frames)
        }
    }

    @Test(arguments: [1, 2, 8, 24, 90, 250], PreviewSize.allCases)
    func crowded(_ count: Int, _ previewSize: PreviewSize) {
        let sizes = (0..<count).map { CGSize(width: ($0 % 12) * 125 + 50, height: 600) }
        let screen = CGSize(width: 1280, height: 800)
        let grid = Grid(sizes: sizes, screen: screen, previewSize: previewSize)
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
