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
    private let login = NSButton(checkboxWithTitle: "Запускать при входе в систему", target: nil, action: nil)
    private let note = NSTextField(wrappingLabelWithString: "")

    init() {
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
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        contentView.addSubview(icon)
        label("Tabule", 113, 42, 368, 25, .bold)
        label("Переключение между окнами по ⌘ Tab", 114, 77, 380, 14, secondary: true)

        for (i, title, caption, button, action) in [
            (0, "Универсальный доступ", "Для ⌘ Tab и управления окнами", ax, #selector(allowAX)),
            (1, "Запись экрана", "Для превью окон. Снимки хранятся в памяти.", screenButton, #selector(allowScreen))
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
        label("Удерживайте ⌘", 35, 283, 160, 13, .semibold)
        label("Tab вперёд, Shift назад, H J K L или стрелки", 171, 283, 337, 13)
        label("Для выбранного", 35, 310, 160, 13, .semibold)
        label("W закрыть, M свернуть, Q выйти, Esc отменить", 171, 310, 337, 13)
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

    func update(ax trusted: Bool, screen granted: Bool, active: Bool, conflict: Bool, failure: Bool, previewsFailed: Bool) {
        for (button, ok) in [(ax, trusted), (screenButton, granted)] {
            button.title = ok ? "✓ Разрешено" : "Разрешить…"
            button.isEnabled = !ok
        }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        finish.isEnabled = trusted
        finish.title = failure ? "Повторить" : (active ? "Готово" : "Включить ⌘ Tab")
        if failure {
            note.stringValue = "macOS не разрешила перехват ⌘ Tab. Проверьте «Универсальный доступ» и перезапустите Tabule."
        } else if conflict {
            note.stringValue = "Сейчас запущен AltTab. Если он также использует ⌘ Tab, завершите AltTab или смените его сочетание клавиш."
        } else if !trusted || !granted || previewsFailed {
            note.stringValue = "В системных настройках включите Tabule в соответствующих разделах. Если превью не появились, завершите и снова откройте Tabule."
        } else {
            note.stringValue = "Отпустите ⌘, чтобы перейти к выбранному окну. Вернуть стандартное переключение можно через значок Tabule в строке меню."
        }
    }

    @objc private func allowAX() { onAccessibility?() }
    @objc private func allowScreen() { onScreen?() }
    @objc private func done() { onContinue?() }
    @objc private func toggleLogin() { onLogin?() }
}
