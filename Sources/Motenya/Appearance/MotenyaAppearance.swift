import SwiftUI

/// How the support UI looks, set in your app's code (`Motenya.appearance = …`); nothing about it is
/// sent to Motenya. Every value is optional: what you leave nil comes from your app's theme (its
/// `AccentColor` and the system colours), then from Motenya's defaults. The names match the web
/// widget's `--motenya-*` CSS properties and the Android SDK's.
///
/// ```swift
/// Motenya.appearance = MotenyaAppearance(
///     light: MotenyaColors(accent: Color("Brand")),
///     colorMode: .dark,              // if your app has its own light/dark switch
///     radius: 16,
///     fontName: "Inter",
///     logo: Image("Logo")
/// )
/// ```
public struct MotenyaAppearance {
    /// Colours in light mode.
    public var light: MotenyaColors
    /// Colours in dark mode.
    public var dark: MotenyaColors
    /// Light, dark, or following the system (the default). Set it if your app has its own switch.
    public var colorMode: MotenyaColorMode
    /// Corner radius of cards, fields, buttons and message bubbles (web: `--motenya-radius`, 12).
    public var radius: CGFloat?
    /// A font your app bundles, by name as for `Font.custom` (web: `--motenya-font`). It scales
    /// with Dynamic Type.
    public var fontName: String?
    /// Body text size; headings scale with it (web: `--motenya-font-size`; iOS's body is 17).
    public var fontSize: CGFloat?
    /// Your logo, shown in the header of the start screen and the chat instead of the knowledge
    /// base's name, which stays its accessibility label. An asset with a dark appearance follows
    /// the support UI's mode, even when `colorMode` differs from the system's. Drawn 28 pt high,
    /// at most 180 pt wide.
    public var logo: Image?
    /// A separate logo for dark mode, when it isn't a dark appearance of `logo`'s asset.
    public var logoDark: Image?

    public init(
        light: MotenyaColors = MotenyaColors(),
        dark: MotenyaColors = MotenyaColors(),
        colorMode: MotenyaColorMode = .system,
        radius: CGFloat? = nil,
        fontName: String? = nil,
        fontSize: CGFloat? = nil,
        logo: Image? = nil,
        logoDark: Image? = nil
    ) {
        self.light = light
        self.dark = dark
        self.colorMode = colorMode
        self.radius = radius
        self.fontName = fontName
        self.fontSize = fontSize
        self.logo = logo
        self.logoDark = logoDark
    }
}

/// One mode's colours; nil keeps the inherited one.
public struct MotenyaColors {
    /// Buttons, links, the user's own messages.
    public var accent: Color?
    /// Text and icons on the accent. Default: white or near-black, whichever reads.
    public var onAccent: Color?
    /// The accent used as text on the background. Default: the accent, darkened or lightened until it reads.
    public var accentText: Color?
    public var text: Color?
    /// Secondary text: hints, dates, statuses.
    public var textMuted: Color?
    public var background: Color?
    /// Cards, the team's messages, fields.
    public var surface: Color?
    public var border: Color?
    /// Errors.
    public var danger: Color?

    public init(
        accent: Color? = nil,
        onAccent: Color? = nil,
        accentText: Color? = nil,
        text: Color? = nil,
        textMuted: Color? = nil,
        background: Color? = nil,
        surface: Color? = nil,
        border: Color? = nil,
        danger: Color? = nil
    ) {
        self.accent = accent
        self.onAccent = onAccent
        self.accentText = accentText
        self.text = text
        self.textMuted = textMuted
        self.background = background
        self.surface = surface
        self.border = border
        self.danger = danger
    }
}

public enum MotenyaColorMode: Sendable, Hashable {
    case system, light, dark
}

public extension Motenya {
    /// The support UI's look; read each time support is shown. See `MotenyaAppearance`.
    static var appearance = MotenyaAppearance()
}
