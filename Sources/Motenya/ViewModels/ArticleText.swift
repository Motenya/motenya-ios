import Foundation

/// Where a tapped link in an article goes.
enum ArticleLinkDestination: Equatable {
    /// Another article of the KB, pushed in the SDK.
    case article(ArticleSeed)
    /// An `http(s)` page or file, in the in-app browser.
    case browser(URL)
    /// `mailto:`, `tel:` and the like, handed to the system.
    case system(URL)
}

/// An article's inlines as text: marks as presentation intents (SwiftUI's `Text` draws them as
/// Markdown's), breaks as newlines, and links as `.link`. A link to another article carries a
/// `motenya-article:` URL, read back by `destination(of:)` when it is tapped.
enum ArticleText {
    static let articleScheme = "motenya-article"

    static func attributed(_ inlines: [ArticleInline]) -> AttributedString {
        inlines.reduce(into: AttributedString()) { text, inline in
            text += attributed(inline)
        }
    }

    /// The words only, for labels.
    static func plain(_ inlines: [ArticleInline]) -> String {
        String(attributed(inlines).characters)
    }

    static func linkURL(_ target: ArticleLinkTarget?) -> URL? {
        switch target {
        case .article(let id, let url):
            var components = URLComponents()
            components.scheme = articleScheme
            components.path = id
            if let url { components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)] }
            return components.url
        case .file(let url, _), .web(let url):
            return url
        case nil:
            return nil
        }
    }

    static func destination(of url: URL) -> ArticleLinkDestination {
        switch url.scheme?.lowercased() {
        case articleScheme:
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let page = components?.queryItems?.first { $0.name == "url" }?.value.flatMap(URL.init(string:))
            return .article(ArticleSeed(id: components?.path ?? "", title: nil, url: page))
        case "http", "https":
            return .browser(url)
        default:
            return .system(url)
        }
    }

    private static func attributed(_ inline: ArticleInline) -> AttributedString {
        switch inline {
        case .text(let string, let marks):
            var run = AttributedString(string)
            let intent = marks.reduce(into: InlinePresentationIntent()) { $0.formUnion($1.intent) }
            if !intent.isEmpty { run.inlinePresentationIntent = intent }
            return run
        case .lineBreak:
            return AttributedString("\n")
        case .link(let target, let inlines):
            var run = attributed(inlines)
            if let url = linkURL(target) { run.link = url }
            return run
        }
    }
}

private extension ArticleMark {
    var intent: InlinePresentationIntent {
        switch self {
        case .bold: .stronglyEmphasized
        case .italic: .emphasized
        case .strike: .strikethrough
        case .code: .code
        }
    }
}
