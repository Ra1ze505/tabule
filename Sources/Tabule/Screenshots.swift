#if DEBUG
import AppKit
import TabuleCore

extension Diagnostics {
    // Draw the real views offscreen. Never enumerate or capture user windows.
    static func render() {
        let canvas = CardCanvas()
        let examples = [
            ("Desert Trails", "com.apple.Safari", 296),
            ("Alpine Lakes", "com.apple.Safari", 296),
            ("Packing List", "com.apple.Notes", 190)
        ]
        for (i, (title, bundle, width)) in examples.enumerated() {
            let size = CGSize(width: width, height: 196)
            let info = WindowInfo(id: WindowKey(1, UInt32(i + 1)), title: title, size: size)
            let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
            let image = NSImage(size: size, flipped: true) { rect in
                drawExample(title, in: rect, isNote: bundle == "com.apple.Notes", warm: i == 0)
                return true
            }
            canvas.cards.append(Card(info: info, icon: icon, preview: image))
        }
        let grid = Grid(sizes: canvas.cards.map { $0.info.size }, screen: CGSize(width: 1440, height: 900))
        canvas.frame = CGRect(origin: .zero, size: grid.viewport)
        canvas.grid = grid
        canvas.solid = true
        canvas.select(1)
        save(canvas, as: "preview")

        guard let icon = NSImage(contentsOfFile: ".build/Tabule.iconset/icon_128x128@2x.png") else {
            print("For the setup screenshot, run swift scripts/Icon.swift .build/Tabule.iconset first.")
            return
        }
        let setup = WelcomeWindow(appIcon: icon)
        setup.appearance = NSAppearance(named: .darkAqua)
        setup.update(ax: false, screen: false, active: false, conflict: false,
                     failure: false, previewsFailed: false, loginEnabled: false)
        setup.layoutIfNeeded()
        save(setup.contentView!.superview!, as: "setup", cornerRadius: 22)
    }

    private static func save(_ view: NSView, as name: String, cornerRadius: CGFloat = 0) {
        let size = view.bounds.size
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2,
                                      pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        // The window server normally clips the frame to rounded corners.
        if cornerRadius > 0 {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            let frame = NSBezierPath(roundedRect: view.bounds, xRadius: cornerRadius, yRadius: cornerRadius)
            NSColor.white.withAlphaComponent(0.35).setStroke()
            frame.lineWidth = 2
            frame.stroke()
            frame.appendRect(view.bounds)
            frame.windingRule = .evenOdd
            frame.addClip()
            view.bounds.fill(using: .clear)
            NSGraphicsContext.restoreGraphicsState()
        }
        let path = URL(fileURLWithPath: ".build/Tabule-\(name).png")
        try! bitmap.representation(using: .png, properties: [:])!.write(to: path)
        print(path.path)
    }

    private static func drawExample(_ title: String, in rect: CGRect, isNote: Bool, warm: Bool) {
        func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                  _ color: NSColor, _ weight: NSFont.Weight = .regular) {
            (string as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                .foregroundColor: color, .font: NSFont.systemFont(ofSize: size, weight: weight)])
        }
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).addClip()
        NSColor(white: 0.16, alpha: 1).setFill()
        rect.fill()
        for (j, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: 7 + j * 7, y: 7, width: 4, height: 4)).fill()
        }
        if isNote {
            text(title, 16, 29, 15, .white, .bold)
            let items = ["Hiking boots", "Trail map", "Water bottle", "Sunscreen", "Rain jacket", "Camera"]
            for (i, item) in items.enumerated() {
                let y = CGFloat(60 + i * 19)
                text(i < 3 ? "●" : "○", 16, y, 10, .systemYellow)
                text(item, 32, y, 10, .white)
            }
            return
        }

        NSColor(white: 0.24, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 68, y: 4, width: 160, height: 10), xRadius: 4, yRadius: 4).fill()
        text("trails.example", 129, 5, 6, .white)
        let sky = warm ? NSColor.systemOrange : NSColor.systemTeal
        NSGradient(starting: sky, ending: .white)?.draw(in: NSRect(x: 0, y: 18, width: 296, height: 150), angle: 90)
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSBezierPath(ovalIn: CGRect(x: warm ? 194 : 62, y: 39, width: 42, height: 42)).fill()
        let ridges: [[Int]] = [
            [80, 57, 78, 64, 87, 100, 91, 82, 98, 79, 63],
            [92, 82, 116, 99, 112, 121, 106, 92, 83, 91, 74],
            [113, 127, 131, 139, 131, 133, 119, 112, 106, 117, 95]
        ]
        for (i, heights) in ridges.enumerated() {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 0, y: 196))
            let points = warm ? heights : Array(heights.reversed())
            for (j, y) in points.enumerated() {
                path.line(to: NSPoint(x: j * 30, y: y))
            }
            path.line(to: NSPoint(x: 300, y: 196))
            NSColor(calibratedHue: warm ? 0.035 : 0.56, saturation: 0.72,
                    brightness: 0.83 - CGFloat(i) * 0.25, alpha: 1).setFill()
            path.fill()
        }
        text(title, 16, 140, 21, .white, .bold)
        text(warm ? "6 miles   ·   Moderate" : "4 miles   ·   Easy", 17, 169, 9, .white, .medium)
    }
}
#endif
