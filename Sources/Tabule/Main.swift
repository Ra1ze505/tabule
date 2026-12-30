import AppKit
import ServiceManagement
import Sparkle
import TabuleCore

@main
struct Tabule {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if Diagnostics.runIfRequested() { return }
        if let identifier = Bundle.main.bundleIdentifier,
           let instance = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .first(where: { $0.processIdentifier != getpid() }) {
            instance.activate(options: [])
            return
        }
        AppTheme.current.apply()
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let switcher = Switcher()
    private var updates: SPUStandardUpdaterController?
    private lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var setup = WelcomeWindow()
    private var timer: Timer?
    private var screen: PermissionState = .request
    private var paused = false
    private var accessibility: PermissionState = .request
    private var tapFailed = false
    private var hasAltTab: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.lwouis.alt-tab-macos").isEmpty
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
            updates = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        }
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        status.button?.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: "Tabule")
            ?? NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Tabule")
        status.button?.toolTip = "Tabule"
        setup.onAccessibility = { [weak self] in self?.requestAX() }
        setup.onScreen = { [weak self] in self?.requestScreen() }
        setup.onContinue = { [weak self] in self?.resume() }
        setup.onLogin = { [weak self] in self?.toggleLogin() }
        sync()
        if accessibility != .allowed || screen != .allowed || tapFailed || (hasAltTab && !UserDefaults.standard.bool(forKey: "sawConflict")) {
            showSetup()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
        timer?.tolerance = 0.4
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSetup()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        switcher.stop()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if setup.isVisible { sync() }
    }

    private func sync() {
        accessibility.refresh(granted: AXIsProcessTrusted())
        if accessibility != .allowed || paused {
            if switcher.enabled { switcher.stop() }
            tapFailed = false
        } else if !switcher.enabled {
            tapFailed = !switcher.start()
        }
        let granted = CGPreflightScreenCaptureAccess()
        if granted != (screen == .allowed) { switcher.screenAccessChanged(granted) }
        screen.refresh(granted: granted)
        status.button?.appearsDisabled = !switcher.enabled
        if setup.isVisible {
            setup.update(ax: accessibility, screen: screen, active: switcher.enabled,
                         conflict: hasAltTab, failure: tapFailed, previewsFailed: switcher.captureFailed)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        func choices<Value: Equatable>(_ title: String, _ options: [(String, Value)],
                                       current: Value, action: Selector) {
            let submenu = NSMenu(title: title)
            for (name, value) in options {
                let item = submenu.addItem(withTitle: name, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = value
                item.state = value == current ? .on : .off
            }
            add(title).submenu = submenu
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        _ = add("Tabule \(version)  ·  " + (switcher.enabled ? "⌘ Tab" : String(localized: "Off")))
        if !Spaces.supported { _ = add(String(localized: "Some windows on other desktops are unavailable")) }
        if screen != .allowed || switcher.captureFailed { _ = add(String(localized: "Window previews unavailable")) }
        if hasAltTab { _ = add(String(localized: "AltTab is running. Check its keyboard shortcut.")) }
        menu.addItem(.separator())
        choices(String(localized: "Preview Size"), PreviewSize.allCases.map { ($0.title, $0) },
                current: switcher.previewSize, action: #selector(changePreviewSize(_:)))
        choices(String(localized: "Theme"), [
            (String(localized: "System"), .system),
            (String(localized: "Light"), .light),
            (String(localized: "Dark"), .dark)
        ], current: AppTheme.current, action: #selector(changeTheme(_:)))
        menu.addItem(.separator())
        _ = add(String(localized: "Permissions and Shortcuts…"), #selector(showSetup))
        _ = add(paused ? String(localized: "Resume ⌘ Tab") : String(localized: "Pause ⌘ Tab"), #selector(togglePause))
        let login = add(String(localized: "Open at Login"), #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        if let updates {
            menu.addItem(.separator())
            let check = add(String(localized: "Check for Updates…"), #selector(SPUStandardUpdaterController.checkForUpdates(_:)))
            check.target = updates
            let automatic = add(String(localized: "Automatically Check for Updates"), #selector(toggleChecks))
            automatic.state = updates.updater.automaticallyChecksForUpdates ? .on : .off
        }
        menu.addItem(.separator())
        _ = add(String(localized: "Quit Tabule"), #selector(quit))
    }

    @objc private func changePreviewSize(_ item: NSMenuItem) {
        guard let size = item.representedObject as? PreviewSize else { return }
        switcher.previewSize = size
    }

    @objc private func changeTheme(_ item: NSMenuItem) {
        guard let theme = item.representedObject as? AppTheme else { return }
        AppTheme.current = theme
    }

    @objc private func showSetup() {
        setup.makeKeyAndOrderFront(nil)
        NSApp.activate()
        sync()
    }

    @objc private func togglePause() {
        paused.toggle()
        sync()
        if !paused && !switcher.enabled { showSetup() }
    }

    private func resume() {
        paused = false
        sync()
        if switcher.enabled {
            if hasAltTab { UserDefaults.standard.set(true, forKey: "sawConflict") }
            setup.orderOut(nil)
        }
    }

    private func requestAX() {
        switch accessibility.action(granted: AXIsProcessTrusted()) {
        case .prompt:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .openSettings:
            openPrivacy("Accessibility")
        case .none: break
        }
        sync()
    }

    private func requestScreen() {
        switch screen.action(granted: CGPreflightScreenCaptureAccess()) {
        case .prompt:
            _ = CGRequestScreenCaptureAccess()
        case .openSettings:
            openPrivacy("ScreenCapture")
        case .none: break
        }
        sync()
    }

    private func openPrivacy(_ page: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + page) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLogin() {
        do {
            let service = SMAppService.mainApp
            if service.status == .enabled { try service.unregister() }
            else if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            else { try service.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "Tabule couldn’t change your login settings.")
            alert.informativeText = String(localized: "Make sure Tabule is in the Applications folder, then try again.")
            alert.runModal()
        }
        sync()
    }

    @objc private func toggleChecks() {
        guard let updater = updates?.updater else { return }
        updater.automaticallyChecksForUpdates.toggle()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
