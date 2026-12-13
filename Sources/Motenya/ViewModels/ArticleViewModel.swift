import Foundation

/// What opens an article before it loads: a search hit (with its title and page) or a link.
struct ArticleSeed: Hashable, Sendable {
    let id: String
    let title: String?
    /// The article's page, for "Open in browser" while loading or when loading fails.
    let url: URL?

    init(id: String, title: String?, url: URL?) {
        self.id = id
        self.title = title
        self.url = url
    }

    init?(hit: SearchHit) {
        guard let id = hit.articleId else { return nil }
        self.init(id: id, title: hit.title, url: hit.url)
    }
}

/// One article: the seed's title at once, the body once loaded.
@MainActor
final class ArticleViewModel: ObservableObject {
    let context: SupportContext
    let seed: ArticleSeed
    @Published private(set) var state: Loadable<WidgetArticle> = .loading

    init(context: SupportContext, seed: ArticleSeed) {
        self.context = context
        self.seed = seed
    }

    var title: String? { state.value?.title ?? seed.title }

    /// The page "Open in browser" opens: once loaded the article's own (none when no live host
    /// serves it), until then the seed's. Only `https`, as the in-app browser takes.
    var browserURL: URL? {
        let url = state.value.map(\.url) ?? seed.url
        return url.flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
    }

    /// The page offered next to Retry: the seed's (a hit's URL) when the article has not loaded.
    var fallbackURL: URL? {
        seed.url.flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
    }

    func load() async {
        if case .loaded = state { return }
        state = .loading
        do {
            state = .loaded(try await context.api.article(seed.id))
        } catch let error as MotenyaError {
            state = .failed(error)
        } catch {
            state = .failed(.wrapping(error))
        }
    }
}
