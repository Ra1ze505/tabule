import AppKit
import Testing
@testable import Tabule

@MainActor
@Test("Appearance menu actions persist and check exactly one item after reopening")
func appearanceMenu() throws {
    let app = NSApplication.shared
    let previous = app.appearance
    let defaults = UserDefaults.standard
    let keys = ["theme", "previewSize"]
    let saved = keys.map { defaults.object(forKey: $0) }
    defer {
        for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
        app.appearance = previous
    }

    func choices(_ title: String, on owner: AppDelegate) throws -> NSMenu {
        let menu = NSMenu()
        owner.menuNeedsUpdate(menu)
        return try #require(menu.item(withTitle: title)?.submenu)
    }
    for (title, names) in [("Preview Size", ["Small", "Medium", "Large", "Auto"]),
                           ("Theme", ["System", "Light", "Dark"])] {
        let owner = AppDelegate()
        let menu = try choices(title, on: owner)
        #expect(menu.items.map(\.title) == names)
        for name in names {
            let item = try #require(menu.item(withTitle: name))
            let action = try #require(item.action)
            #expect(app.sendAction(action, to: owner, from: item))
            let reopened = try choices(title, on: AppDelegate())
            #expect(reopened.items.filter { $0.state == .on }.map(\.title) == [name])
            if title == "Theme" {
                let expected: NSAppearance.Name? = name == "System" ? nil : (name == "Dark" ? .darkAqua : .aqua)
                #expect(app.appearance?.name == expected)
            }
        }
    }
}
