import CoreGraphics
import Foundation

/// All frames use a flipped, top-left origin in points. The overlay never stretches a thumbnail.
public struct Grid: Sendable {
    public let frames: [CGRect]
    public let rows: [Range<Int>]
    public let size: CGSize
    public let viewport: CGSize
    public let inset: CGFloat
    public let previewHeight: CGFloat

    public init(sizes: [CGSize], screen: CGSize) {
        let margin: CGFloat = screen.width < 900 ? 16 : 30
        inset = margin
        let available = max(124, floor(screen.width * 0.97) - margin * 2)
        let maxHeight = max(150, floor(screen.height * 0.90))
        let ratios = sizes.map { min(2, max(0.78, $0.width / max($0.height, 1))) }
        var height = min(196, floor(screen.height * 0.23), floor((available - 24) / 2))
        var lines: [Range<Int>] = []
        var widths: [CGFloat] = []
        var lineWidths: [CGFloat] = []
        repeat {
            lines.removeAll()
            lineWidths.removeAll()
            widths = ratios.map { round($0 * height) + 24 }
            var start = 0
            var width: CGFloat = 0
            for (i, w) in widths.enumerated() {
                if width + w > available, i > start {
                    lines.append(start..<i)
                    lineWidths.append(width)
                    width = 0
                    start = i
                }
                width += w
            }
            if start < widths.count {
                lines.append(start..<widths.count)
                lineWidths.append(width)
            }
            if CGFloat(lines.count) * (height + 56) + margin * 2 <= maxHeight || height <= 80 { break }
            height = max(80, height - 8)
        } while true

        previewHeight = height
        let totalWidth = (lineWidths.max() ?? 0) + margin * 2
        let totalHeight = (height + 56) * CGFloat(lines.count) + 2 * margin
        var rects = [CGRect]()
        for (row, line) in lines.enumerated() {
            var x = floor((totalWidth - lineWidths[row]) / 2)
            for i in line {
                rects.append(CGRect(x: x, y: margin + CGFloat(row) * (height + 56),
                                    width: widths[i], height: height + 55))
                x += widths[i]
            }
        }
        frames = rects
        rows = lines
        size = CGSize(width: totalWidth, height: totalHeight)
        viewport = CGSize(width: totalWidth, height: min(maxHeight, totalHeight))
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

    public func index(at point: CGPoint, offset: CGFloat) -> Int? {
        guard CGRect(origin: .zero, size: viewport).contains(point) else { return nil }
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
