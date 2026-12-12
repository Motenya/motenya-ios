import Testing
@testable import Motenya

/// The same cases as the Android SDK's ThemeTokensTest, so both platforms resolve alike.
@Suite("Theme tokens")
struct ThemeTokensTests {
    private func resolve(overrides: TokenColors = TokenColors(), host: TokenColors = TokenColors(), dark: Bool = false, legacy: RGBA? = nil) -> ResolvedTokens {
        resolveTokens(overrides: overrides, legacyAccent: legacy, host: host, dark: dark)
    }

    @Test func nothingSetGivesTheWebWidgetsDefaults() {
        let tokens = resolve()
        #expect(tokens.accent == RGBA(hex: 0x4F46E5))
        #expect(tokens.background == .white)
        #expect(tokens.onAccent == .white)
    }

    @Test func theHostThemeFillsWhatTheAppLeavesUnset() {
        let tokens = resolve(host: TokenColors(accent: RGBA(hex: 0x00695C), background: RGBA(hex: 0xFAFAFA)))
        #expect(tokens.accent == RGBA(hex: 0x00695C))
        #expect(tokens.background == RGBA(hex: 0xFAFAFA))
    }

    @Test func theAppsAppearanceWinsOverTheHostTheme() {
        let tokens = resolve(
            overrides: TokenColors(accent: RGBA(hex: 0xFFBA33), surface: RGBA(hex: 0x222222)),
            host: TokenColors(accent: RGBA(hex: 0x00695C), surface: .white)
        )
        #expect(tokens.accent == RGBA(hex: 0xFFBA33))
        #expect(tokens.surface == RGBA(hex: 0x222222))
    }

    @Test func aHostAccentThatVanishesOnTheBackgroundFallsBackToTheDefault() {
        #expect(resolve(host: TokenColors(accent: RGBA(hex: 0xEEEEEE), background: .white)).accent == RGBA(hex: 0x4F46E5))
    }

    @Test func anExplicitAccentIsKeptEvenWhenPale() {
        #expect(resolve(overrides: TokenColors(accent: RGBA(hex: 0xEEEEEE))).accent == RGBA(hex: 0xEEEEEE))
    }

    @Test func theDeprecatedAccentColorStillAppliesUnlessAppearanceSetsOne() {
        #expect(resolve(legacy: RGBA(hex: 0xFFBA33)).accent == RGBA(hex: 0xFFBA33))
        #expect(resolve(overrides: TokenColors(accent: RGBA(hex: 0x00FF00)), legacy: RGBA(hex: 0xFFBA33)).accent == RGBA(hex: 0x00FF00))
    }

    @Test func textOnAndAroundALightAccentStaysReadable() {
        let tokens = resolve(overrides: TokenColors(accent: RGBA(hex: 0xFFBA33)))
        #expect(contrast(tokens.onAccent, tokens.accent) >= 4.5)
        #expect(contrast(tokens.accentText, tokens.background) >= 4.5)
    }

    @Test func darkModeUsesTheDarkDefaultsAndAReadableAccentText() {
        let tokens = resolve(dark: true)
        #expect(tokens.background != .white)
        #expect(contrast(tokens.text, tokens.background) >= 7)
        #expect(contrast(tokens.accentText, tokens.background) >= 4.5)
    }

    @Test func unreadableHostTextFallsBackToTheDefault() {
        let tokens = resolve(host: TokenColors(text: RGBA(hex: 0xF0F0F0), background: .white))
        #expect(contrast(tokens.text, tokens.background) >= 4.5)
    }

    @Test func aLightOnlyHostThemeDoesntLeakItsNeutralsIntoDarkMode() {
        let tokens = resolve(host: TokenColors(accent: RGBA(hex: 0x00695C), text: RGBA(hex: 0x111111), background: RGBA(hex: 0xFAFAFA)), dark: true)
        #expect(tokens.background.luminance < 0.5)
        #expect(contrast(tokens.text, tokens.background) >= 7)
        #expect(tokens.accent == RGBA(hex: 0x00695C))
    }

    @Test func aGreyHostAccentIsTreatedAsUnset() {
        #expect(resolve(host: TokenColors(accent: RGBA(hex: 0xE0E0E0)), dark: true).accent == RGBA(hex: 0x818CF8))
    }

    @Test func theDarkLogoAppliesInDarkModeOnlyFallingBackToTheLogo() {
        #expect(logoFor(logo: nil as Int?, logoDark: nil, dark: true) == nil)
        #expect(logoFor(logo: 1, logoDark: 2, dark: false) == 1)
        #expect(logoFor(logo: 1, logoDark: 2, dark: true) == 2)
        #expect(logoFor(logo: 1, logoDark: nil, dark: true) == 1)
    }
}
