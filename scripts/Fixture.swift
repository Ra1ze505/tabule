import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
var windows = [NSWindow]()
for i in 0...1 {
    let win = NSWindow(contentRect: NSRect(x: 180 + i * 120, y: 100 + i * 80, width: 460, height: 280),
                       styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    win.collectionBehavior = [.fullScreenPrimary]
    win.title = "Tabule Fixture"
    win.backgroundColor = i == 0 ? .systemIndigo : .systemTeal
    win.isReleasedWhenClosed = false
    win.makeKeyAndOrderFront(nil)
    windows.append(win)
}
app.activate()
app.run()
