import AppKit
import TabuleCore

@MainActor
enum Diagnostics {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        if args.contains("--check") {
            let inventory = Spaces.inventory()
            let timing = KeyRepeatTiming.system
            print("RepeatDelay=\(timing.delay) RepeatInterval=\(timing.interval)")
            print("Accessibility=\(AXIsProcessTrusted()) ScreenCapture=\(CGPreflightScreenCaptureAccess()) SpacesAPIs=\(Spaces.supported)")
            print("Displays=\(NSScreen.screens.count) Spaces=\(inventory?.count ?? 0) WindowServerIDs=\(inventory?.ids.count ?? 0) Elsewhere=\(inventory?.elsewhere.count ?? 0)")
            return true
        }
        #if DEBUG
        if args.contains("--probe") || args.contains("--smoke") || args.contains("--test-previews") {
            Task {
                if args.contains("--test-previews") {
                    let result = await testPreviews()
                    exit(result ? 0 : 1)
                } else if args.contains("--smoke") {
                    do { try await smoke() }
                    catch { print("FAIL: \(error)"); exit(1) }
                } else { await probe() }
                exit(0)
            }
            NSApp.run()
            return true
        }
        if args.contains("--render") {
            render()
            return true
        }
        #endif
        return false
    }

    #if DEBUG
    private static func probe() async {
        guard AXIsProcessTrusted() else { print("Accessibility not granted"); return }
        let server = WindowServer()
        let apps = Switcher.applications()
        let spaces = Spaces.inventory()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        for pass in 1...2 {
            let start = ContinuousClock.now
            let snapshot = await server.snapshot(apps: apps, front: front)
            let windows = snapshot.windows
            let other = windows.filter { spaces?.elsewhere.contains($0.id.number) == true }
            let grouped = Dictionary(grouping: windows, by: { $0.id.pid })
            print("Pass \(pass): windows=\(windows.count) unique=\(Set(windows.map(\.id)).count) apps=\(grouped.count) multi=\(grouped.values.filter { $0.count > 1 }.count) otherSpaces=\(other.count) minimized=\(windows.filter(\.minimized).count) hidden=\(windows.filter(\.hidden).count) focused=\(snapshot.focused != nil) time=\(start.duration(to: .now))")
        }
    }

    private static func render() {
        let canvas = CardCanvas()
        let sizes = [219, 312, 288, 169, 156, 155, 190, 153, 156, 190, 190]
        let grid = Grid(sizes: sizes.map { CGSize(width: $0, height: 196) },
                        screen: CGSize(width: 1792, height: 1120))
        canvas.frame = CGRect(origin: .zero, size: grid.viewport)
        canvas.grid = grid
        canvas.solid = true
        let examples = ["Обзор проекта", "Окна — Tabule", "Документы", "Идеи для отпуска",
                        "Список покупок", "Заметки", "Март", "Эскизы", "Терминал", "Материалы", "Календарь"]
        let bundles = ["com.apple.TextEdit", "com.apple.Safari", "com.apple.finder", "com.apple.Notes",
                       "com.apple.Notes", "com.apple.Notes", "com.apple.iCal", "com.apple.TextEdit",
                       "com.apple.Terminal", "com.apple.finder", "com.apple.iCal"]
        for (i, title) in examples.enumerated() {
            let size = CGSize(width: sizes[i], height: 196)
            let info = WindowInfo(id: WindowKey(1, UInt32(i + 1)), title: title, size: size, minimized: i == 8)
            let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundles[i])
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
            let thumbnail = NSImage(size: size, flipped: true) { rect in
                NSColor(white: 0.145, alpha: 1).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
                for (j, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                    color.setFill()
                    NSBezierPath(ovalIn: CGRect(x: 4 + j * 5, y: 5, width: 3, height: 3)).fill()
                }
                NSColor(white: i == 8 ? 0.01 : 0.10, alpha: 1).setFill()
                NSRect(x: 0, y: 14, width: rect.width, height: 182).fill()
                if i == 8 {
                    ("$ swift build" as NSString).draw(at: CGPoint(x: 7, y: 22), withAttributes: [
                        .foregroundColor: NSColor.systemGreen, .font: NSFont.monospacedSystemFont(ofSize: 6, weight: .medium)])
                } else {
                    NSColor(white: 0.135, alpha: 1).setFill()
                    NSRect(x: 0, y: 14, width: rect.width * 0.24, height: 182).fill()
                    (title as NSString).draw(at: CGPoint(x: rect.width * 0.28, y: 26), withAttributes: [
                        .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 7, weight: .semibold)])
                    for k in 0..<13 {
                        NSColor.white.withAlphaComponent(0.13).setFill()
                        NSRect(x: 6, y: 23 + CGFloat(k * 8), width: rect.width * 0.14, height: 2).fill()
                        if k % 5 == 0 { NSColor(calibratedHue: CGFloat(i) / 11, saturation: 0.6, brightness: 0.9, alpha: 0.8).setFill() }
                        NSRect(x: rect.width * 0.28, y: 46 + CGFloat(k * 9),
                               width: rect.width * (0.32 + CGFloat((k * 7 + i) % 8) * 0.04), height: 2).fill()
                    }
                }
                return true
            }
            canvas.cards.append(Card(info: info, icon: icon, preview: thumbnail))
        }
        canvas.select(0)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(grid.size.width) * 2,
                                      pixelsHigh: Int(grid.size.height) * 2, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        context.cgContext.translateBy(x: 0, y: grid.size.height * 2)
        context.cgContext.scaleBy(x: 2, y: -2)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        canvas.draw(canvas.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let path = URL(fileURLWithPath: ".build/Tabule-preview.png")
        try! bitmap.representation(using: .png, properties: [:])!.write(to: path)
        print(path.path)
    }
    #endif
}
