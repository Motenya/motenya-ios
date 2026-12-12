import Foundation

// The support UI's palette, resolved as the Android SDK's (`internal/ui/common/Theme.kt`) and the
// web widget's `--motenya-*` properties: the app's `Motenya.appearance`, else its own theme, else
// Motenya's defaults. Platform-neutral, so `swift test` covers it.

/// An sRGB colour, components 0…1.
struct RGBA: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double = 1

    /// `0xRRGGBB`, opaque.
    init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    static let white = RGBA(hex: 0xFFFFFF)
    static let black = RGBA(hex: 0x000000)

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Not a grey: some saturation (HSV), so a placeholder tint isn't taken for a brand colour.
    var isChromatic: Bool {
        let high = max(red, green, blue)
        let low = min(red, green, blue)
        return high > 0 && (high - low) / high >= 0.15
    }

    /// `fraction` of the way to `other`.
    func mixed(with other: RGBA, _ fraction: Double) -> RGBA {
        RGBA(
            red: red + (other.red - red) * fraction,
            green: green + (other.green - green) * fraction,
            blue: blue + (other.blue - blue) * fraction,
            alpha: alpha + (other.alpha - alpha) * fraction
        )
    }

    /// This colour at `opacity`, laid over an opaque `background`.
    func over(_ background: RGBA, opacity: Double) -> RGBA {
        background.mixed(with: RGBA(red: red, green: green, blue: blue), opacity)
    }
}

/// WCAG contrast ratio, 1…21.
func contrast(_ a: RGBA, _ b: RGBA) -> Double {
    let (high, low) = a.luminance > b.luminance ? (a.luminance, b.luminance) : (b.luminance, a.luminance)
    return (high + 0.05) / (low + 0.05)
}

/// What the app or its theme sets; any of it may be missing.
struct TokenColors: Equatable, Sendable {
    var accent: RGBA?
    var onAccent: RGBA?
    var accentText: RGBA?
    var text: RGBA?
    var textMuted: RGBA?
    var background: RGBA?
    var surface: RGBA?
    var border: RGBA?
    var danger: RGBA?
}

/// The resolved palette the screens draw with.
struct ResolvedTokens: Equatable, Sendable {
    let accent: RGBA
    let onAccent: RGBA
    let accentText: RGBA
    /// The accent faintly over the background: chips, the confirmation's circle, the avatar.
    let accentSoft: RGBA
    let text: RGBA
    let textMuted: RGBA
    let background: RGBA
    let surface: RGBA
    let border: RGBA
    let danger: RGBA
    let dark: Bool
}

private let ink = RGBA(hex: 0x111827)

/// The web widget's palette.
enum TokenDefaults {
    static let light = TokenColors(
        accent: RGBA(hex: 0x4F46E5), text: ink, textMuted: RGBA(hex: 0x5B6472), background: .white,
        surface: RGBA(hex: 0xF6F7F9), border: RGBA(hex: 0xE5E7EB), danger: RGBA(hex: 0xB42318)
    )
    static let dark = TokenColors(
        accent: RGBA(hex: 0x818CF8), text: RGBA(hex: 0xF3F4F6), textMuted: RGBA(hex: 0xA0A8B5), background: RGBA(hex: 0x111318),
        surface: RGBA(hex: 0x1C1F26), border: RGBA(hex: 0x2E333D), danger: RGBA(hex: 0xF97066)
    )
}

/// The app's `overrides` win, then the `host` theme's colours that read, then the defaults.
func resolveTokens(overrides: TokenColors, legacyAccent: RGBA?, host hostColors: TokenColors, dark: Bool) -> ResolvedTokens {
    let defaults = dark ? TokenDefaults.dark : TokenDefaults.light
    // A theme made for the other mode has nothing to say about this mode's neutrals.
    let hostMatchesMode = hostColors.background.map { ($0.luminance < 0.5) == dark } ?? true
    let host = hostMatchesMode ? hostColors : TokenColors(accent: hostColors.accent, danger: hostColors.danger)
    func pick(_ override: RGBA?, _ hosted: RGBA?, _ fallback: RGBA?) -> RGBA { override ?? hosted ?? fallback! }

    let background = pick(overrides.background, host.background, defaults.background)
    let text = pick(overrides.text, host.text.flatMap { contrast($0, background) >= 4.5 ? $0 : nil }, defaults.text)
    // A host tint that vanishes on the background, or a grey placeholder, isn't a brand colour.
    // The app's explicit choice is always kept.
    let accent = overrides.accent ?? legacyAccent
        ?? host.accent.flatMap { contrast($0, background) >= 2 && $0.isChromatic ? $0 : nil }
        ?? defaults.accent!
    return ResolvedTokens(
        accent: accent,
        onAccent: overrides.onAccent ?? onColor(for: accent),
        accentText: overrides.accentText ?? readable(accent, on: background),
        accentSoft: accent.over(background, opacity: dark ? 0.22 : 0.12),
        text: text,
        textMuted: pick(overrides.textMuted, host.textMuted.flatMap { contrast($0, background) >= 3 ? $0 : nil }, defaults.textMuted),
        background: background,
        surface: pick(overrides.surface, host.surface, defaults.surface),
        border: pick(overrides.border, host.border, defaults.border),
        danger: pick(overrides.danger, host.danger, defaults.danger),
        dark: dark
    )
}

/// White or near-black, whichever reads better on `color`.
private func onColor(for color: RGBA) -> RGBA {
    contrast(.white, color) >= contrast(ink, color) ? .white : ink
}

/// `color` moved toward black or white until it reaches 4.5:1 on `background`.
private func readable(_ color: RGBA, on background: RGBA) -> RGBA {
    let target: RGBA = background.luminance > 0.5 ? .black : .white
    var step = 0.0
    var candidate = color
    while contrast(candidate, background) < 4.5, step < 1 {
        step += 0.05
        candidate = color.mixed(with: target, step)
    }
    return candidate
}

/// The logo for this mode: `logoDark` in dark mode when set, else `logo`.
func logoFor<Logo>(logo: Logo?, logoDark: Logo?, dark: Bool) -> Logo? {
    dark ? logoDark ?? logo : logo
}
