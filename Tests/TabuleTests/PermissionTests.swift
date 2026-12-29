import AppKit
import Testing
@testable import Tabule

@Test("Permission prompts are independent and only requested once per launch")
func permissionRequests() {
    var accessibility = PermissionState.request
    var screen = PermissionState.request
    #expect(accessibility.action(granted: false) == .prompt)
    accessibility.refresh(granted: false)
    #expect(accessibility.action(granted: false) == .openSettings)
    #expect(screen.action(granted: false) == .prompt)

    // A grant can arrive between the last poll and the next click.
    #expect(screen.action(granted: true) == .none)
    screen.refresh(granted: true)
    #expect(screen == .allowed)
    #expect(accessibility == .settings)
    screen.refresh(granted: false)
    #expect(screen.action(granted: false) == .openSettings)
    accessibility.refresh(granted: true)
    #expect(accessibility == .allowed)
}

@MainActor
@Test("The setup window shows recovery steps until macOS grants access")
func permissionSetup() throws {
    _ = NSApplication.shared
    let window = WelcomeWindow(appIcon: nil)
    let views = try #require(window.contentView).subviews
    let buttons = views.compactMap { $0 as? NSButton }
    let labels = views.compactMap { $0 as? NSTextField }
    func update(_ ax: PermissionState, _ screen: PermissionState) {
        window.update(ax: ax, screen: screen, active: ax == .allowed, conflict: true,
                      failure: false, previewsFailed: false, loginEnabled: false)
    }

    update(.request, .request)
    #expect(buttons.filter { $0.title == "Allow…" && $0.isEnabled }.count == 2)
    update(.settings, .allowed)
    #expect(buttons.contains { $0.title == "Settings…" && $0.isEnabled })
    #expect(buttons.contains { $0.title == "Enable ⌘ Tab" && !$0.isEnabled })
    let note = try #require(labels.first { $0.stringValue.contains("remove Tabule") })
    let size = try #require(note.cell).cellSize(forBounds: note.bounds)
    #expect(size.height <= note.bounds.height)
    update(.allowed, .settings)
    #expect(buttons.contains { $0.title == "Done" && $0.isEnabled })
    #expect(note.stringValue.contains("remove Tabule"))
    update(.allowed, .allowed)
    #expect(buttons.filter { $0.title == "✓ Allowed" && !$0.isEnabled }.count == 2)
    #expect(!note.stringValue.contains("remove Tabule"))
}
