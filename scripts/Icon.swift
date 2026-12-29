import AppKit

func draw() {
    func color(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
    func plate(_ rect: CGRect, _ radius: CGFloat, _ top: NSColor, _ bottom: NSColor, _ shadow: CGFloat) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        let depth = NSShadow()
        depth.shadowOffset = NSSize(width: 0, height: -12)
        depth.shadowBlurRadius = shadow
        depth.shadowColor = color(0x001237, alpha: 0.38)
        depth.set()
        bottom.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -90)
        NSColor.white.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 3
        path.stroke()
    }
    plate(CGRect(x: 100, y: 100, width: 824, height: 824), 188, color(0x4C8FFF), color(0x1939AB), 23)
    plate(CGRect(x: 212, y: 380, width: 488, height: 364), 64, color(0xC4EAFF), color(0x729BFF), 15)
    plate(CGRect(x: 316, y: 270, width: 496, height: 370), 64, .white, color(0xDFE8FF), 25)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 438, y: 454))
    arrow.line(to: NSPoint(x: 626, y: 454))
    arrow.move(to: NSPoint(x: 556, y: 529))
    arrow.line(to: NSPoint(x: 631, y: 454))
    arrow.line(to: NSPoint(x: 556, y: 379))
    arrow.move(to: NSPoint(x: 700, y: 536))
    arrow.line(to: NSPoint(x: 700, y: 372))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 37
    color(0x2858DA).setStroke()
    arrow.stroke()
}

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let pixels = base * multiplier
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let graphics = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.current = graphics
        let scale = CGFloat(pixels) / 1024
        graphics.cgContext.scaleBy(x: scale, y: scale)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(base)x\(base)" + (multiplier == 2 ? "@2x.png" : ".png")
        try image.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(file))
    }
}
