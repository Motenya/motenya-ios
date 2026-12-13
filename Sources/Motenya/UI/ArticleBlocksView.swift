#if canImport(UIKit)
import SwiftUI
import UIKit

/// An article's blocks, top to bottom. Text colour comes from the parent (a quote mutes it);
/// links take the tint and go through the environment's `openURL`.
struct ArticleBlocksView: View {
    let blocks: [ArticleBlock]
    var spacing: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                ArticleBlockView(block: block)
            }
        }
    }
}

private struct ArticleBlockView: View {
    @Themed private var theme: SupportTheme
    let block: ArticleBlock

    var body: some View {
        switch block {
        case .heading(let level, let inlines):
            Text(ArticleText.attributed(inlines))
                .font(theme.font(Self.style(level), weight: level <= 3 ? .bold : .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, level <= 2 ? 8 : 4)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let inlines):
            Text(ArticleText.attributed(inlines))
                .font(theme.font(.body))
                .fixedSize(horizontal: false, vertical: true)
        case .list(let ordered, let start, let items):
            ArticleListView(ordered: ordered, start: start, items: items)
        case .quote(let blocks):
            ArticleBlocksView(blocks: blocks, spacing: 8)
                .foregroundStyle(theme.textMuted)
                .padding(.leading, 15)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(theme.border).frame(width: 3)
                }
        case .code(_, let text):
            ArticleCodeView(text: text)
        case .table(let align, let header, let rows):
            ArticleTableView(align: align, header: header, rows: rows)
        case .image(let url, let alt, _):
            ArticleImageView(url: url, alt: alt)
        case .video(let url, let thumbnailURL, let title):
            ArticleVideoView(url: url, thumbnailURL: thumbnailURL, title: title)
        case .divider:
            theme.border.frame(height: 1).padding(.vertical, 4)
        }
    }

    private static func style(_ level: Int) -> Font.TextStyle {
        switch level {
        case 1: .title2
        case 2: .title3
        case 3: .headline
        case 4: .body
        case 5: .subheadline
        default: .footnote
        }
    }
}

private struct ArticleListView: View {
    @Themed private var theme: SupportTheme
    @Environment(\.articleStrings) private var strings
    let ordered: Bool
    let start: Int
    let items: [ArticleListItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    marker(index: index, checked: item.checked)
                    ArticleBlocksView(blocks: item.blocks, spacing: 6)
                }
            }
        }
    }

    @ViewBuilder
    private func marker(index: Int, checked: Bool?) -> some View {
        if let checked {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(theme.font(.body))
                .foregroundStyle(checked ? theme.accentText : theme.textMuted)
                .accessibilityLabel(strings.text(checked ? "article.taskDone" : "article.taskOpen"))
        } else if ordered {
            Text("\(start + index).").font(theme.font(.body)).monospacedDigit()
        } else {
            Text("•").font(theme.font(.body)).accessibilityHidden(true)
        }
    }
}

private struct ArticleCodeView: View {
    @Themed private var theme: SupportTheme
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.radius, 8), style: .continuous)
        ScrollView(.horizontal) {
            Text(text)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(theme.text)
                .textSelection(.enabled)
                .padding(12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: shape)
        .overlay(shape.strokeBorder(theme.border))
    }
}

private struct ArticleTableView: View {
    @Themed private var theme: SupportTheme
    let align: [ArticleAlign]
    let header: [[ArticleInline]]
    let rows: [[[ArticleInline]]]

    private var columns: Range<Int> {
        0..<max(header.count, align.count, rows.map(\.count).max() ?? 0)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.radius, 8), style: .continuous)
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(columns, id: \.self) { column in
                        cell(header, column, header: true).gridColumnAlignment(alignment(column).horizontal)
                    }
                }
                .background(theme.surface)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    theme.border.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(columns, id: \.self) { column in cell(row, column, header: false) }
                    }
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.border))
    }

    private func cell(_ cells: [[ArticleInline]], _ column: Int, header: Bool) -> some View {
        let inlines = cells.indices.contains(column) ? cells[column] : []
        return WidthCap(maxWidth: 240) {
            Text(ArticleText.attributed(inlines))
                .font(theme.font(.subheadline, weight: header ? .semibold : nil))
                .multilineTextAlignment(alignment(column).text)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func alignment(_ column: Int) -> (horizontal: HorizontalAlignment, text: TextAlignment) {
        switch align.indices.contains(column) ? align[column] : .none {
        case .center: (.center, .center)
        case .right: (.trailing, .trailing)
        case .left, .none: (.leading, .leading)
        }
    }
}

/// Proposes at most `maxWidth` to its content, so a cell's text wraps inside a horizontal scroll
/// view (which proposes no width at all).
private struct WidthCap: SwiftUI.Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: min(proposal.width ?? maxWidth, maxWidth), height: nil)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

private struct ArticleImageView: View {
    @Themed private var theme: SupportTheme
    let url: URL
    let alt: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.radius, 8), style: .continuous)
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit().clipShape(shape)
            case .failure:
                Image(systemName: "photo")
                    .foregroundStyle(theme.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(theme.surface, in: shape)
            default:
                theme.surface.frame(height: 160).overlay(ProgressView()).clipShape(shape)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel(alt)
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(alt.isEmpty)
    }
}

/// A YouTube video: its thumbnail with a play mark; tapping opens the video outside the SDK.
private struct ArticleVideoView: View {
    @Themed private var theme: SupportTheme
    @Environment(\.articleStrings) private var strings
    let url: URL
    let thumbnailURL: URL
    let title: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.radius, 8), style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            Button { UIApplication.shared.open(url) } label: {
                Color.black
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: thumbnailURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            theme.surface
                        }
                    }
                    .overlay {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 56))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.55))
                    }
                    .clipShape(shape)
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title ?? strings.text("article.playVideo"))
            if let title {
                Text(title).font(theme.font(.footnote)).foregroundStyle(theme.textMuted).accessibilityHidden(true)
            }
        }
    }
}

private struct ArticleStringsKey: EnvironmentKey {
    static var defaultValue: Strings { Strings(.en) }
}

extension EnvironmentValues {
    /// The support UI's strings, for the article's blocks.
    var articleStrings: Strings {
        get { self[ArticleStringsKey.self] }
        set { self[ArticleStringsKey.self] = newValue }
    }
}
#endif
