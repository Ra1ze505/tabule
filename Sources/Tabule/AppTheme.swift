import AppKit

enum AppTheme: String, CaseIterable {
    case system, light, dark

    private static let key = "theme"

    @MainActor static var current: Self {
        get { stored(in: .standard) }
        set { newValue.select(in: .standard) }
    }

    static func stored(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    @MainActor func select(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.key)
        apply()
    }

    @MainActor func apply() {
        // All windows inherit the application appearance. A nil override keeps tracking macOS.
        NSApplication.shared.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
struct PanelPalette {
    let material: NSVisualEffectView.Material
    let surface: NSColor
    let border: NSColor
    let foreground: NSColor
    let selection: NSColor
    let outline: NSColor
    let shadow: NSColor

    init(appearance: NSAppearance, reduceTransparency: Bool, increaseContrast: Bool) {
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let solid = reduceTransparency || increaseContrast
        material = solid ? .windowBackground : (dark ? .hudWindow : .popover)
        let ink: NSColor = dark ? .white : .black
        surface = NSColor(white: dark ? 0.09 : 0.98, alpha: solid ? 1 : 0.80)
        foreground = ink.withAlphaComponent(increaseContrast ? 1 : 0.92)
        border = ink.withAlphaComponent(increaseContrast ? 0.85 : (dark ? 0.31 : 0.24))
        shadow = NSColor.black.withAlphaComponent(dark ? 0.55 : 0.24)
        if dark {
            outline = increaseContrast ? .white : NSColor(srgbRed: 0.42, green: 0.74, blue: 1, alpha: 1)
            selection = NSColor(srgbRed: 0.18, green: 0.47, blue: 1, alpha: 0.22)
        } else {
            outline = increaseContrast ? .black : NSColor(srgbRed: 0, green: 0.32, blue: 0.78, alpha: 1)
            selection = NSColor(srgbRed: 0, green: 0.40, blue: 1, alpha: 0.14)
        }
    }
}
