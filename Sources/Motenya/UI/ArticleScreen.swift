#if canImport(UIKit)
import SwiftUI

/// A KB article drawn natively: the seed's title at once, the body once loaded. Links to other
/// articles push another article screen; web pages and files open in the in-app browser.
struct ArticleScreen: View {
    @StateObject private var model: ArticleViewModel
    private let openArticle: (ArticleSeed) -> Void
    @State private var browsing: IdentifiedURL?
    @Themed private var theme: SupportTheme

    init(model: @autoclosure @escaping () -> ArticleViewModel, openArticle: @escaping (ArticleSeed) -> Void) {
        _model = StateObject(wrappedValue: model())
        self.openArticle = openArticle
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let title = model.title {
                    Text(title)
                        .font(theme.font(.title, weight: .bold))
                        .foregroundStyle(theme.text)
                        .accessibilityAddTraits(.isHeader)
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Layout.screenPadding)
        }
        .environment(\.openURL, OpenURLAction(handler: open))
        .environment(\.articleStrings, strings)
        .supportScreen(theme)
        .navigationTitle(model.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let url = model.browserURL {
                ToolbarItem(placement: .primaryAction) {
                    Button { browsing = IdentifiedURL(url: url) } label: { Image(systemName: "safari") }
                        .accessibilityLabel(strings.text("article.openInBrowser"))
                }
            }
        }
        .sheet(item: $browsing) { SafariView(url: $0.url).ignoresSafeArea() }
        .task { await model.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
        case .failed:
            VStack(alignment: .leading, spacing: 12) {
                ProblemText(text: strings.text("article.failed"))
                HStack(spacing: 16) {
                    Button(strings.text("retry")) { Task { await model.load() } }
                    if let url = model.fallbackURL {
                        Button(strings.text("article.openInBrowser")) { browsing = IdentifiedURL(url: url) }
                    }
                }
                .font(theme.font(.subheadline, weight: .medium))
                .foregroundStyle(theme.accentText)
            }
        case .loaded(let article):
            ArticleBlocksView(blocks: article.blocks)
                .foregroundStyle(theme.text)
                .tint(theme.accentText)
        }
    }

    private func open(_ url: URL) -> OpenURLAction.Result {
        switch ArticleText.destination(of: url) {
        case .article(let seed):
            openArticle(seed)
            return .handled
        case .browser(let url):
            browsing = IdentifiedURL(url: url)
            return .handled
        case .system:
            return .systemAction
        }
    }
}
#endif
