#if canImport(UIKit)
import SwiftUI
import UIKit

/// The resolved look every screen draws with: the tokens as colours, the radius, fonts and logo.
struct SupportTheme {
    let tokens: ResolvedTokens
    let radius: CGFloat
    let logo: Image?
    private let fontName: String?
    private let fontScale: CGFloat?

    var accent: Color { Color(tokens.accent) }
    var onAccent: Color { Color(tokens.onAccent) }
    var accentText: Color { Color(tokens.accentText) }
    var accentSoft: Color { Color(tokens.accentSoft) }
    var text: Color { Color(tokens.text) }
    var textMuted: Color { Color(tokens.textMuted) }
    var background: Color { Color(tokens.background) }
    var surface: Color { Color(tokens.surface) }
    var border: Color { Color(tokens.border) }
    var danger: Color { Color(tokens.danger) }
    var colorScheme: ColorScheme { tokens.dark ? .dark : .light }

    /// `Motenya.appearance` over the app's theme in `dark` or light mode.
    @MainActor
    init(dark: Bool, appearance: MotenyaAppearance = Motenya.appearance) {
        let colors = dark ? appearance.dark : appearance.light
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        tokens = resolveTokens(
            overrides: colors.tokens(traits),
            legacyAccent: Motenya.legacyAccentColor.map { RGBA(UIColor($0), traits) },
            host: hostColors(traits),
            dark: dark
        )
        radius = appearance.radius ?? 12
        logo = logoFor(logo: appearance.logo, logoDark: appearance.logoDark, dark: dark)
        fontName = appearance.fontName
        fontScale = appearance.fontSize.map { $0 / 17 }
    }

    /// The text style in the app's font and size, still scaling with Dynamic Type.
    func font(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> Font {
        let font: Font
        if let fontName {
            font = .custom(fontName, size: Self.baseSize(style) * (fontScale ?? 1), relativeTo: style)
        } else if let fontScale {
            font = .system(size: UIFontMetrics(forTextStyle: style.uiStyle).scaledValue(for: Self.baseSize(style) * fontScale))
        } else {
            font = .system(style)
        }
        return weight.map { font.weight($0) } ?? font
    }

    /// iOS's sizes at the default Dynamic Type setting.
    private static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }
}

/// The app's theme: its `AccentColor` asset, and the system colours, in the given mode.
private func hostColors(_ traits: UITraitCollection) -> TokenColors {
    func color(_ color: UIColor) -> RGBA { RGBA(color, traits) }
    return TokenColors(
        accent: UIColor(named: "AccentColor").map(color),
        text: color(.label),
        textMuted: color(.secondaryLabel),
        background: color(.systemBackground),
        surface: color(.secondarySystemBackground),
        border: color(.separator).over(color(.systemBackground)),
        danger: color(.systemRed)
    )
}

private extension MotenyaColors {
    func tokens(_ traits: UITraitCollection) -> TokenColors {
        func rgba(_ color: Color?) -> RGBA? { color.map { RGBA(UIColor($0), traits) } }
        return TokenColors(
            accent: rgba(accent), onAccent: rgba(onAccent), accentText: rgba(accentText), text: rgba(text),
            textMuted: rgba(textMuted), background: rgba(background), surface: rgba(surface), border: rgba(border), danger: rgba(danger)
        )
    }
}

extension RGBA {
    /// `color` as it looks in `traits`, clamped to sRGB.
    init(_ color: UIColor, _ traits: UITraitCollection) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func clamp(_ value: CGFloat) -> Double { min(max(Double(value), 0), 1) }
        self.init(red: clamp(red), green: clamp(green), blue: clamp(blue), alpha: clamp(alpha))
    }

    /// A translucent colour (a separator) as it shows on `background`.
    func over(_ background: RGBA) -> RGBA { over(background, opacity: alpha) }
}

extension Color {
    init(_ rgba: RGBA) {
        self.init(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }
}

private extension Font.TextStyle {
    var uiStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .callout: .callout
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

private struct SupportThemeKey: EnvironmentKey {
    static var defaultValue: SupportTheme? { nil }
}

extension EnvironmentValues {
    /// Set by `ThemedSupport`; nil outside it.
    var motenyaTheme: SupportTheme? {
        get { self[SupportThemeKey.self] }
        set { self[SupportThemeKey.self] = newValue }
    }
}

/// Resolves the theme for the mode (the app's choice, else the system's) and hands it down.
struct ThemedSupport<Content: View>: View {
    @Environment(\.colorScheme) private var systemScheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        let mode = Motenya.appearance.colorMode
        let dark = mode == .system ? systemScheme == .dark : mode == .dark
        let theme = SupportTheme(dark: dark)
        content()
            .environment(\.motenyaTheme, theme)
            .environment(\.colorScheme, theme.colorScheme)
            .tint(theme.accent)
            .foregroundStyle(theme.text)
            .font(theme.font(.body))
    }
}

/// The theme of the support UI the view is in.
@propertyWrapper
struct Themed: DynamicProperty {
    @Environment(\.motenyaTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    @MainActor var wrappedValue: SupportTheme { theme ?? SupportTheme(dark: scheme == .dark) }
}

extension View {
    /// A support screen: the theme's background, and a navigation bar in its mode.
    func supportScreen(_ theme: SupportTheme) -> some View {
        background(theme.background.ignoresSafeArea())
            .toolbarBackground(theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar)
    }

    /// The screen's title, or the app's logo in its place (the title stays its label).
    func brandedTitle(_ title: String, theme: SupportTheme) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let logo = theme.logo {
                    ToolbarItem(placement: .principal) {
                        logo.resizable()
                            .scaledToFit()
                            .frame(maxWidth: 180, maxHeight: 28)
                            .accessibilityLabel(title)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
    }
}
#endif
