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
    #endif
}
