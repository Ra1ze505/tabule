import AppKit

// Finder draws the real application and Applications alias over this artwork.
let size = NSSize(width: 640, height: 360)
let directory = URL(fileURLWithPath: CommandLine.arguments[1])

func rgb(_ value: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: alpha)
}

func title(_ string: String, centerY: CGFloat, points: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let line = NSAttributedString(string: string, attributes: [
        .font: NSFont.systemFont(ofSize: points, weight: weight),
        .foregroundColor: color,
    ])
    let bounds = line.size()
    line.draw(at: CGPoint(x: round((size.width - bounds.width) / 2),
                          y: round(size.height - centerY - bounds.height / 2)))
}

func draw() {
    NSGradient(starting: rgb(0xF9FBFF), ending: rgb(0xDCE9FF))?
        .draw(in: CGRect(origin: .zero, size: size), angle: -90)
    for (x, y, radius, hue) in [(25, 82, 285, 0xA8CAFF), (615, 66, 265, 0xB9BFFF)] {
        let origin = CGPoint(x: x, y: y)
        NSGradient(starting: rgb(hue, alpha: 0.45), ending: rgb(hue, alpha: 0))?
            .draw(fromCenter: origin, radius: 0, toCenter: origin, radius: CGFloat(radius), options: [])
    }
    title("Установка Tabule", centerY: 57, points: 30, weight: .bold, color: rgb(0x142954))
    title("Перетащите Tabule в папку «Программы»", centerY: 96, points: 17,
          weight: .regular, color: rgb(0x394F76))

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 275, y: 150))
    arrow.line(to: NSPoint(x: 365, y: 150))
    arrow.move(to: NSPoint(x: 339, y: 176))
    arrow.line(to: NSPoint(x: 365, y: 150))
    arrow.line(to: NSPoint(x: 339, y: 124))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 9
    rgb(0x3064E3).setStroke()
    arrow.stroke()
}

for scale in 1...2 {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                               pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    draw()
    NSGraphicsContext.restoreGraphicsState()
    rep.size = size
    let name = scale == 1 ? "background.png" : "background@2x.png"
    try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
}
