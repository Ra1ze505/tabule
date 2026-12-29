import AppKit
import Testing
@testable import Tabule

@Suite("Appearance")
@MainActor
struct ThemeTests {
    @Test func preferencesRoundTrip() throws {
        let suite = "TabuleTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let app = NSApplication.shared
        let original = app.appearance
        defer {
            defaults.removePersistentDomain(forName: suite)
            app.appearance = original
        }

        #expect(AppTheme.stored(in: defaults) == .system)
        defaults.set("unknown", forKey: "theme")
        #expect(AppTheme.stored(in: defaults) == .system)
        #expect(AppTheme.allCases.map(\.rawValue) == ["system", "light", "dark"])
        for theme in [AppTheme.light, .dark, .system] {
            theme.select(in: defaults)
            let reloaded = try #require(UserDefaults(suiteName: suite))
            #expect(AppTheme.stored(in: reloaded) == theme)
            #expect(reloaded.string(forKey: "theme") == theme.rawValue)
            let expected: NSAppearance.Name? = switch theme {
            case .light: .aqua
            case .dark: .darkAqua
            case .system: nil
            }
            #expect(app.appearance?.bestMatch(from: [.aqua, .darkAqua]) == expected)
        }
    }

    @Test func existingWindowsFollowThemeChanges() throws {
        let app = NSApplication.shared
        let original = app.appearance
        defer { app.appearance = original }
        let panel = SwitchPanel()
        let window = try #require(panel.canvas.window)
        let canvas = panel.canvas
        let backdrop = try #require(canvas.superview as? NSVisualEffectView)
        let setup = WelcomeWindow(appIcon: nil)

        for theme in [AppTheme.light, .dark, .light] {
            theme.apply()
            let expected: NSAppearance.Name = theme == .dark ? .darkAqua : .aqua
            #expect(setup.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == expected)
            #expect(canvas.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == expected)
            #expect((canvas.palette.surface.whiteComponent < 0.5) == (theme == .dark))
            #expect(backdrop.material == canvas.palette.material)
        }

        AppTheme.system.apply()
        #expect(app.appearance == nil)
        #expect(setup.appearance == nil)
        #expect(canvas.appearance == nil)
        // Simulate changes in the inherited appearance without changing any system settings.
        window.appearance = NSAppearance(named: .darkAqua)
        #expect(canvas.palette.surface.whiteComponent < 0.5)
        window.appearance = NSAppearance(named: .aqua)
        #expect(canvas.palette.surface.whiteComponent > 0.5)
    }

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func accessiblePalettes(_ name: NSAppearance.Name) throws {
        let appearance = try #require(NSAppearance(named: name))
        let regular = PanelPalette(appearance: appearance, reduceTransparency: false, increaseContrast: false)
        let opaque = PanelPalette(appearance: appearance, reduceTransparency: true, increaseContrast: false)
        let contrast = PanelPalette(appearance: appearance, reduceTransparency: false, increaseContrast: true)
        #expect(regular.material == (name == .darkAqua ? .hudWindow : .popover))
        #expect(regular.surface.alphaComponent < 1)
        #expect(opaque.material == .windowBackground)
        #expect(opaque.surface.alphaComponent == 1)
        #expect(contrast.surface.alphaComponent == 1)
        #expect(contrast.border.alphaComponent > regular.border.alphaComponent)
        #expect(contrast.foreground.alphaComponent == 1)
        #expect(contrast.outline == (name == .darkAqua ? NSColor.white : .black))
    }

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func titleAndSelectionContrast(_ name: NSAppearance.Name) throws {
        let appearance = try #require(NSAppearance(named: name))
        let palette = PanelPalette(appearance: appearance, reduceTransparency: false, increaseContrast: false)
        // Use the least favorable desktop color behind the translucent surface.
        let surface = try blend(palette.surface, over: name == .darkAqua ? .white : .black)
        let selected = try blend(palette.selection, over: surface)
        for background in [surface, selected] {
            let titleRatio = try contrast(palette.foreground, on: background)
            let outlineRatio = try contrast(palette.outline, on: background)
            #expect(titleRatio >= 4.5)
            #expect(outlineRatio >= 3)
        }
    }

    private func blend(_ color: NSColor, over background: NSColor) throws -> NSColor {
        try #require(background.blended(withFraction: color.alphaComponent, of: color.withAlphaComponent(1)))
    }

    private func contrast(_ color: NSColor, on background: NSColor) throws -> CGFloat {
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ color: NSColor) throws -> CGFloat {
            let rgb = try #require(color.usingColorSpace(.sRGB))
            return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
                + 0.0722 * linear(rgb.blueComponent)
        }
        let a = try luminance(blend(color, over: background))
        let b = try luminance(background)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
