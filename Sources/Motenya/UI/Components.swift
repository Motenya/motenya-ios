#if canImport(UIKit)
import SwiftUI

/// A group of content on the surface colour, bordered, with the theme's radius.
struct SupportCard<Content: View>: View {
    @Themed private var theme: SupportTheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).strokeBorder(theme.border))
    }
}

/// A divider between rows of a `SupportCard`.
struct CardDivider: View {
    @Themed private var theme: SupportTheme

    var body: some View {
        theme.border.frame(height: 1)
    }
}

/// A section heading above a card.
struct SectionTitle: View {
    @Themed private var theme: SupportTheme
    let text: String

    var body: some View {
        Text(text)
            .font(theme.font(.subheadline, weight: .semibold))
            .foregroundStyle(theme.text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Secondary text: hints, dates.
struct HintText: View {
    @Themed private var theme: SupportTheme
    let text: String

    var body: some View {
        Text(text).font(theme.font(.footnote)).foregroundStyle(theme.textMuted)
    }
}

/// A problem in the danger colour.
struct ProblemText: View {
    @Themed private var theme: SupportTheme
    let text: String

    var body: some View {
        Text(text).font(theme.font(.footnote)).foregroundStyle(theme.danger)
    }
}

/// The main action of a screen: full width, filled with the accent.
struct PrimaryButtonStyle: ButtonStyle {
    let theme: SupportTheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.font(.body, weight: .semibold))
            .foregroundStyle(theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 20)
            .background(theme.accent, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
    }
}

/// A quieter action: outlined, in the accent as text.
struct SecondaryButtonStyle: ButtonStyle {
    let theme: SupportTheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.font(.subheadline, weight: .semibold))
            .foregroundStyle(theme.accentText)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .overlay(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).strokeBorder(theme.border))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A ticket's status as a small pill: open and waiting stand out, resolved and closed recede.
struct StatusChip: View {
    @Themed private var theme: SupportTheme
    let status: TicketStatus
    let strings: Strings

    var body: some View {
        let active = status == .open || status == .pending
        Text(strings.status(status))
            .font(theme.font(.caption, weight: .medium))
            .foregroundStyle(active ? theme.accentText : theme.textMuted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(active ? theme.accentSoft : theme.border.opacity(0.5)))
    }
}

/// Every text field of the support UI (form, search, composers): on the surface, bordered. One
/// style, so the fields cannot drift apart.
struct SupportFieldStyle: ViewModifier {
    enum Shape {
        /// The theme's radius (forms, search).
        case form
        /// A rounder, shorter pill (the reply and chat composers).
        case composer
    }

    let theme: SupportTheme
    var invalid = false
    var shape = Shape.form

    func body(content: Content) -> some View {
        let outline = RoundedRectangle(cornerRadius: shape == .form ? theme.radius : 20, style: .continuous)
        content
            .padding(.horizontal, 14)
            .padding(.vertical, shape == .form ? 12 : 10)
            .background(theme.surface, in: outline)
            .overlay(outline.strokeBorder(invalid ? theme.danger : theme.border))
    }
}

/// A labelled field of a form.
struct LabeledField<Field: View>: View {
    @Themed private var theme: SupportTheme
    let label: String
    @ViewBuilder let field: () -> Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(theme.font(.subheadline, weight: .medium)).foregroundStyle(theme.text)
            field()
        }
    }
}

extension View {
    func supportField(_ theme: SupportTheme, invalid: Bool = false, shape: SupportFieldStyle.Shape = .form) -> some View {
        modifier(SupportFieldStyle(theme: theme, invalid: invalid, shape: shape))
    }
}

/// Spacing of a screen's scrolling content.
enum Layout {
    static let screenPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 12
}
#endif
