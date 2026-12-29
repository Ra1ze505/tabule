import AppKit
import ServiceManagement

final class WelcomeWindow: NSWindow {
    var onAccessibility: (() -> Void)?
    var onScreen: (() -> Void)?
    var onLogin: (() -> Void)?
    var onContinue: (() -> Void)?
    private let ax = NSButton()
    private let screenButton = NSButton()
    private let finish = NSButton()
    private let login = NSButton(checkboxWithTitle: "Open at Login", target: nil, action: nil)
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
        label("Switch between windows with ⌘ Tab", 114, 77, 380, 14, secondary: true)

        for (i, title, caption, button, action) in [
            (0, "Accessibility", "Switch, close, and minimize windows with the keyboard.", ax, #selector(allowAX)),
            (1, "Screen Recording", "Preview windows without saving images to disk.", screenButton, #selector(allowScreen))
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
        label("Hold ⌘", 35, 283, 130, 13, .semibold)
        label("Tab forward  ·  Shift back  ·  H J K L or arrow keys", 171, 283, 337, 13)
        label("Actions", 35, 310, 130, 13, .semibold)
        label("W close  ·  M minimize  ·  Q quit app  ·  Esc cancel", 171, 310, 337, 13)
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

    func update(ax trusted: Bool, screen granted: Bool, active: Bool, conflict: Bool, failure: Bool,
                previewsFailed: Bool, loginEnabled: Bool = SMAppService.mainApp.status == .enabled) {
        for (button, ok) in [(ax, trusted), (screenButton, granted)] {
            button.title = ok ? "✓ Allowed" : "Allow…"
            button.isEnabled = !ok
        }
        login.state = loginEnabled ? .on : .off
        finish.isEnabled = trusted
        finish.title = failure ? "Try Again" : (active ? "Done" : "Enable ⌘ Tab")
        if failure {
            note.stringValue = "Tabule couldn’t enable ⌘ Tab. Check Accessibility in System Settings, then quit and reopen Tabule."
        } else if conflict {
            note.stringValue = "AltTab is running. If it also uses ⌘ Tab, quit AltTab or change its shortcut."
        } else if !trusted || !granted {
            note.stringValue = "Click Allow to open System Settings, then turn on Tabule. If previews don’t appear, quit and reopen Tabule."
        } else if previewsFailed {
            note.stringValue = "Window previews are unavailable. Check Screen Recording in System Settings, then quit and reopen Tabule."
        } else {
            note.stringValue = "Click a preview or release ⌘ to switch windows. Choose a preview size and theme from the Tabule menu in the menu bar."
        }
    }

    @objc private func allowAX() { onAccessibility?() }
    @objc private func allowScreen() { onScreen?() }
    @objc private func done() { onContinue?() }
    @objc private func toggleLogin() { onLogin?() }
}
