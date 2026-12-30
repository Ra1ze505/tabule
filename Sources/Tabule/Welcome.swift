import AppKit
import ServiceManagement

// macOS may stop showing prompts after the first request. Recheck the
// running process even if System Settings still lists an older build.
enum PermissionState {
    case request, settings, allowed
    enum Action { case prompt, openSettings, none }

    mutating func refresh(granted: Bool) {
        if granted { self = .allowed }
        else if self == .allowed { self = .settings }
    }

    mutating func action(granted: Bool) -> Action {
        guard !granted else { return .none }
        guard self == .request else { return .openSettings }
        self = .settings
        return .prompt
    }

    var title: String {
        switch self {
        case .request: String(localized: "Allow…")
        case .settings: String(localized: "Settings…")
        case .allowed: String(localized: "✓ Allowed")
        }
    }
}

final class WelcomeWindow: NSWindow {
    var onAccessibility: (() -> Void)?
    var onScreen: (() -> Void)?
    var onLogin: (() -> Void)?
    var onContinue: (() -> Void)?
    private let ax = NSButton()
    private let screenButton = NSButton()
    private let finish = NSButton()
    private let login = NSButton(checkboxWithTitle: String(localized: "Open at Login"), target: nil, action: nil)
    private let note = NSTextField(wrappingLabelWithString: "")

    init(appIcon: NSImage? = NSApp.applicationIconImage) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 528, height: 486),
                   styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "Tabule"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        center()
        guard let contentView else { return }
        func label(_ text: String, _ x: CGFloat, _ top: CGFloat, _ width: CGFloat,
                   _ size: CGFloat, _ weight: NSFont.Weight = .regular, secondary: Bool = false) {
            let field = NSTextField(labelWithString: text)
            field.font = NSFont.systemFont(ofSize: size, weight: weight)
            field.textColor = secondary ? .secondaryLabelColor : .labelColor
            field.frame = NSRect(x: x, y: 486 - top - size - 7, width: width, height: size + 7)
            contentView.addSubview(field)
        }

        let icon = NSImageView(frame: NSRect(x: 25, y: 377, width: 76, height: 76))
        icon.image = appIcon
        icon.imageScaling = .scaleProportionallyUpOrDown
        contentView.addSubview(icon)
        label("Tabule", 113, 42, 368, 25, .bold)
        label(String(localized: "Switch between windows with ⌘ Tab"), 114, 77, 380, 14, secondary: true)

        for (i, title, caption, button, action) in [
            (0, String(localized: "Accessibility"),
             String(localized: "Switch, close, and minimize windows with the keyboard."), ax, #selector(allowAX)),
            (1, String(localized: "Screen Recording"),
             String(localized: "Preview windows without saving images to disk."), screenButton, #selector(allowScreen))
        ] {
            let top = CGFloat(133 + i * 64)
            label(title, 35, top, 320, 14, .semibold)
            label(caption, 35, top + 23, 330, 12, secondary: true)
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            button.frame = NSRect(x: 368, y: 486 - top - 40, width: 130, height: 32)
            contentView.addSubview(button)
        }
        let line = NSBox(frame: NSRect(x: 35, y: 220, width: 458, height: 1))
        line.boxType = .separator
        contentView.addSubview(line)
        label(String(localized: "Hold ⌘"), 35, 283, 130, 13, .semibold)
        label(String(localized: "Tab forward  ·  Shift back  ·  H J K L or arrow keys"), 171, 283, 337, 13)
        label(String(localized: "Actions"), 35, 310, 130, 13, .semibold)
        label(String(localized: "W close  ·  M minimize  ·  Q quit app  ·  Esc cancel"), 171, 310, 337, 13)
        note.frame = NSRect(x: 35, y: 63, width: 458, height: 61)
        note.font = .systemFont(ofSize: 12.5)
        note.textColor = .secondaryLabelColor
        contentView.addSubview(note)
        login.frame = NSRect(x: 34, y: 27, width: 280, height: 24)
        login.target = self
        login.action = #selector(toggleLogin)
        contentView.addSubview(login)
        finish.frame = NSRect(x: 328, y: 22, width: 170, height: 34)
        finish.target = self
        finish.bezelStyle = .rounded
        finish.action = #selector(done)
        finish.keyEquivalent = "\r"
        contentView.addSubview(finish)
    }

    func update(ax accessibility: PermissionState, screen: PermissionState, active: Bool, conflict: Bool, failure: Bool,
                previewsFailed: Bool, loginEnabled: Bool = SMAppService.mainApp.status == .enabled) {
        for (button, state) in [(ax, accessibility), (screenButton, screen)] {
            button.title = state.title
            button.isEnabled = state != .allowed
        }
        login.state = loginEnabled ? .on : .off
        finish.isEnabled = accessibility == .allowed
        finish.title = if failure { String(localized: "Try Again") }
            else if active { String(localized: "Done") }
            else { String(localized: "Enable ⌘ Tab") }
        if failure {
            note.stringValue = String(localized: "Tabule couldn’t enable ⌘ Tab. Check Accessibility in System Settings, then quit and reopen Tabule.")
        } else if accessibility == .settings || screen == .settings {
            note.stringValue = String(localized: "Click Settings… and turn on Tabule. If it’s already on, remove Tabule with −, then use + to add it back from Applications. Quit and reopen Tabule.")
        } else if accessibility != .allowed || screen != .allowed {
            note.stringValue = String(localized: "Click Allow… for each permission and follow the macOS prompts. Quit and reopen Tabule if macOS asks you to.")
        } else if conflict {
            note.stringValue = String(localized: "AltTab is running. If it also uses ⌘ Tab, quit AltTab or change its shortcut.")
        } else if previewsFailed {
            note.stringValue = String(localized: "Window previews are unavailable. Check Screen Recording in System Settings, then quit and reopen Tabule.")
        } else {
            note.stringValue = String(localized: "Click a preview or release ⌘ to switch windows. Choose a preview size and theme from the Tabule menu in the menu bar.")
        }
    }

    @objc private func allowAX() { onAccessibility?() }
    @objc private func allowScreen() { onScreen?() }
    @objc private func done() { onContinue?() }
    @objc private func toggleLogin() { onLogin?() }
}
