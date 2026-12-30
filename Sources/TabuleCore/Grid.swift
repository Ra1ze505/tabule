import CoreGraphics
import Foundation

public enum PreviewSize: Int, CaseIterable, Sendable {
    case small = 0, medium = 1, large = 2, auto = 3

    public var title: String {
        switch self {
        case .small: String(localized: "Small")
        case .medium: String(localized: "Medium")
        case .large: String(localized: "Large")
        case .auto: String(localized: "Auto")
        }
    }

    public var iconSize: CGFloat {
        switch self {
        case .small: 16
        case .medium: 26
        case .large, .auto: 28
        }
    }

    public var fontSize: CGFloat {
        switch self {
        case .small: 13
        case .medium: 14
        case .large, .auto: 16
        }
    }

    fileprivate var landscapeRows: CGFloat {
        switch self {
        case .small: 5
        case .medium: 4
        case .large, .auto: 3
        }
    }
}

/// All frames use a flipped, top-left origin in points. The overlay never stretches a thumbnail.
public struct Grid: Sendable {
    public let frames: [CGRect]
    public let rows: [Range<Int>]
    public let size: CGSize
    public let viewport: CGSize
    public let inset: CGFloat
    public let resolvedSize: PreviewSize
    public let previewLimit: CGSize
    public var previewHeight: CGFloat { previewLimit.height }

    public init(sizes: [CGSize], screen: CGSize, previewSize: PreviewSize = .large,
                physicalSize: CGSize? = nil) {
        // Keep the panel within a comfortable viewing width on large external displays.
        var fraction: CGFloat = 0.9
        if let mm = physicalSize, mm.width > 0, mm.height > 0,
           abs(mm.width / mm.height - screen.width / screen.height) < 0.2 {
            fraction = min(fraction, max(0.45, 600 / mm.width))
        }
        let panel = CGSize(width: (screen.width * fraction).rounded(), height: (screen.height * 0.8).rounded())
        let portrait = screen.height > screen.width
        if previewSize == .auto {
            // Measure actual rows. Narrow windows can fit at a larger size than wide ones.
            for candidate in [PreviewSize.large, .medium] {
                let grid = Grid(sizes: sizes, panel: panel, portrait: portrait, fixedSize: candidate)
                if grid.size.height <= panel.height {
                    self = grid
                    return
                }
            }
        }
        self.init(sizes: sizes, panel: panel, portrait: portrait, fixedSize: previewSize == .auto ? .small : previewSize)
    }

    private init(sizes: [CGSize], panel: CGSize, portrait: Bool, fixedSize: PreviewSize) {
        resolvedSize = fixedSize
        let padding: CGFloat = if #available(macOS 26, *) { 28 } else { 18 }
        let gap: CGFloat = 1
        inset = padding + gap
        let available = max(1, panel.width - 2 * inset)
        let capacity = fixedSize.landscapeRows + (portrait ? 3 : 0)
        // Round down so an exact row count never scrolls due to accumulated rounding.
        let overhead = 24 + fixedSize.iconSize + 5
        let availableHeight = panel.height - 2 * inset + gap
        let rowStep = max(overhead + 24 + gap, floor(availableHeight / capacity))
        let height = rowStep - gap - overhead

        // Reserve title space for narrow windows and bound panoramic windows in both orientations.
        let innerWidth = available + 2 * gap
        let wide = panel.width >= panel.height
        let unit = innerWidth / capacity * (wide ? panel.height / max(1, panel.width) : 1)
        let narrowest = max(innerWidth * 0.09, unit * (wide ? 0.7 : 1.3)) - 2 * gap
        let widest = min(innerWidth * 0.30, unit * (wide ? 1.5 : 2.1)) - 2 * gap
        let minWidth = min(available, max(80, narrowest.rounded()))
        let maxWidth = min(available, max(minWidth, widest.rounded()))
        previewLimit = CGSize(width: max(1, maxWidth - 24), height: height)

        var lines: [Range<Int>] = []
        var widths: [CGFloat] = []
        var lineWidths: [CGFloat] = []
        var start = 0
        var width: CGFloat = 0
        for (i, source) in sizes.enumerated() {
            let scaledWidth = source.width * min(1, height / max(1, source.height))
            let cardWidth = min(maxWidth, max(minWidth, scaledWidth.rounded() + 24))
            if i > start, width + gap + cardWidth > available {
                lines.append(start..<i)
                lineWidths.append(width)
                width = 0
                start = i
            }
            widths.append(cardWidth)
            width += cardWidth + (i == start ? 0 : gap)
        }
        if start < sizes.count {
            lines.append(start..<sizes.count)
            lineWidths.append(width)
        }

        let totalWidth = (lineWidths.max() ?? 0) + inset * 2
        let totalHeight = rowStep * CGFloat(lines.count) + 2 * inset - gap
        var rects = [CGRect]()
        for (row, line) in lines.enumerated() {
            var x = floor((totalWidth - lineWidths[row]) / 2)
            for i in line {
                rects.append(CGRect(x: x, y: inset + CGFloat(row) * rowStep,
                                    width: widths[i], height: rowStep - gap))
                x += widths[i] + gap
            }
        }
        frames = rects
        rows = lines
        size = CGSize(width: totalWidth, height: totalHeight)
        let fullRows = max(1, floor(availableHeight / rowStep))
        let visibleHeight = min(panel.height, fullRows * rowStep + 2 * inset - gap)
        viewport = CGSize(width: totalWidth, height: min(visibleHeight, totalHeight))
    }

    public func move(from index: Int, _ direction: Direction, repeating: Bool = false) -> Int {
        guard frames.indices.contains(index) else { return 0 }
        switch direction {
        case .next:
            return repeating ? min(index + 1, frames.count - 1) : (index + 1) % frames.count
        case .previous:
            return repeating ? max(index - 1, 0) : (index + frames.count - 1) % frames.count
        case .up, .down:
            guard let current = rows.firstIndex(where: { $0.contains(index) }) else { return index }
            let target = rows[(current + (direction == .up ? -1 : 1) + rows.count) % rows.count]
            let x = frames[index].midX
            return target.min { abs(frames[$0].midX - x) < abs(frames[$1].midX - x) } ?? index
        }
    }

    /// Hit testing and drawing must clip scrolled rows at the same boundaries.
    public var visibleContent: CGRect {
        CGRect(origin: .zero, size: viewport).insetBy(dx: 0, dy: inset)
    }

    public func index(at point: CGPoint, offset: CGFloat) -> Int? {
        guard visibleContent.contains(point) else { return nil }
        let contentPoint = CGPoint(x: point.x, y: point.y + offset)
        return frames.firstIndex { $0.contains(contentPoint) }
    }

    public func clampedOffset(_ offset: CGFloat) -> CGFloat {
        max(0, min(size.height - viewport.height, offset))
    }

    public func scrollOffset(for index: Int, current: CGFloat) -> CGFloat {
        guard frames.indices.contains(index) else { return 0 }
        let rect = frames[index]
        return clampedOffset(min(rect.minY - inset, max(current, rect.maxY + inset - viewport.height)))
    }
}
