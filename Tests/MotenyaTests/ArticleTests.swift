import Foundation
import Testing
@testable import Motenya

private func text(_ string: String, _ marks: ArticleMark...) -> ArticleInline {
    .text(string, marks: Set(marks))
}

private func paragraph(_ string: String) -> ArticleBlock {
    .paragraph([text(string)])
}

@Suite("Articles")
struct ArticleDecodingTests {
    private func article() throws -> WidgetArticle {
        try JSONDecoder.widgetAPI.decode(WidgetArticle.self, from: Data(Fixture.article.utf8))
    }

    @Test func searchHitsCarryTheArticleId() throws {
        let results = try JSONDecoder.widgetAPI.decode(SearchResults.self, from: Data(Fixture.search.utf8))
        #expect(results.hits[0].articleId == "A1")
        #expect(ArticleSeed(hit: results.hits[0]) == ArticleSeed(id: "A1", title: "Reset your password", url: URL(string: "https://help.acme.test/a/reset")))
        let older = try JSONDecoder.widgetAPI.decode(SearchHit.self, from: Data(#"{"title":"T","url":"https://h.test/a","snippet":[]}"#.utf8))
        #expect(older.articleId == nil)
        #expect(ArticleSeed(hit: older) == nil)
    }

    @Test func readsEveryBlockAndSkipsWhatItCannotRead() throws {
        let article = try article()
        #expect(article.id == "A1")
        #expect(article.title == "Reset your password")
        #expect(article.url == URL(string: "https://help.acme.test/en/reset"))
        #expect(article.blocks == [
            .heading(level: 2, inlines: [text("Set "), text("up", .bold)]),
            .paragraph([
                text("One "), text("two", .italic), text("three", .strike), text("four", .code), .lineBreak,
                .link(target: .article(id: "A2", url: URL(string: "https://help.acme.test/en/other")), inlines: [text("other")]),
                .link(target: .file(url: try #require(URL(string: "https://media.motenya.app/01HZ/Price%20list.pdf")), name: "Price list.pdf"), inlines: [text("pdf")]),
                .link(target: .web(url: try #require(URL(string: "mailto:a@acme.test"))), inlines: [text("mail")]),
                .link(target: nil, inlines: [text("later")]),
            ]),
            .list(ordered: true, start: 3, items: [
                ArticleListItem(checked: nil, blocks: [
                    paragraph("first"),
                    .list(ordered: false, start: 1, items: [ArticleListItem(checked: nil, blocks: [paragraph("nested")])]),
                ]),
            ]),
            .list(ordered: false, start: 1, items: [
                ArticleListItem(checked: true, blocks: [paragraph("done")]),
                ArticleListItem(checked: false, blocks: [paragraph("todo")]),
            ]),
            .quote([paragraph("quoted")]),
            .code(language: "js", text: "let a = 1"),
            .code(language: nil, text: "plain"),
            .table(align: [.left, .right, .none, .none], header: [[text("A")], [text("B")]], rows: [[[text("a")], [text("b")]]]),
            .image(url: try #require(URL(string: "https://media.motenya.app/a.png")), alt: "Shot", title: "Title"),
            .video(
                url: try #require(URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")),
                thumbnailURL: try #require(URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")),
                title: nil
            ),
            .divider,
        ])
    }

    @Test func anArticleWithoutPageOrBlocksStillReads() throws {
        let json = #"{"id":"A","title":"T","language":"en","url":null,"updatedAt":"2026-12-01T10:00:00.000Z","body":{"version":1,"blocks":[{"type":"new"}]}}"#
        let article = try JSONDecoder.widgetAPI.decode(WidgetArticle.self, from: Data(json.utf8))
        #expect(article.url == nil)
        #expect(article.blocks.isEmpty)
    }
}

@Suite("Article text and links")
struct ArticleTextTests {
    @Test func marksBecomePresentationIntents() {
        let attributed = ArticleText.attributed([text("a", .bold, .italic), .lineBreak, text("b", .strike), text("c", .code)])
        let intents = attributed.runs.map(\.inlinePresentationIntent)
        #expect(intents == [[.stronglyEmphasized, .emphasized], nil, .strikethrough, .code])
        #expect(ArticleText.plain([text("a"), .lineBreak, .link(target: nil, inlines: [text("b")])]) == "a\nb")
    }

    @Test func linksRouteByKind() throws {
        let page = try #require(URL(string: "https://help.acme.test/en/other"))
        let articleURL = try #require(ArticleText.linkURL(.article(id: "01HZA", url: page)))
        #expect(articleURL.scheme == ArticleText.articleScheme)
        #expect(ArticleText.destination(of: articleURL) == .article(ArticleSeed(id: "01HZA", title: nil, url: page)))
        let bare = try #require(ArticleText.linkURL(.article(id: "01HZB", url: nil)))
        #expect(ArticleText.destination(of: bare) == .article(ArticleSeed(id: "01HZB", title: nil, url: nil)))

        let file = try #require(URL(string: "https://media.motenya.app/01HZ/a.pdf"))
        #expect(ArticleText.destination(of: try #require(ArticleText.linkURL(.file(url: file, name: "a.pdf")))) == .browser(file))
        let mail = try #require(URL(string: "mailto:a@acme.test"))
        #expect(ArticleText.destination(of: try #require(ArticleText.linkURL(.web(url: mail)))) == .system(mail))
        #expect(ArticleText.linkURL(nil) == nil)

        let linked = ArticleText.attributed([.link(target: .web(url: file), inlines: [text("x")]), text("y")])
        #expect(linked.runs.map(\.link) == [file, nil])
    }
}

@MainActor
@Suite("Article screen")
struct ArticleViewModelTests {
    private let seed = ArticleSeed(id: "A1", title: "From the hit", url: URL(string: "https://help.acme.test/a/reset"))

    @Test func showsTheHitsTitleThenTheArticle() async throws {
        let transport = FakeTransport(routes: ["GET articles/A1": [.json(Fixture.article)]])
        let model = ArticleViewModel(context: try context(transport), seed: seed)
        #expect(model.title == "From the hit")
        #expect(model.browserURL == seed.url)
        await model.load()
        #expect(model.title == "Reset your password")
        #expect(model.browserURL == URL(string: "https://help.acme.test/en/reset"))
        #expect(model.state.value?.blocks.isEmpty == false)
        // Same caller rules as search: no credential.
        #expect(transport.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func failureOffersTheHitsPageThenRetries() async throws {
        let transport = FakeTransport(routes: ["GET articles/A1": [.error(404, "not-found"), .json(Fixture.article)]])
        let model = ArticleViewModel(context: try context(transport), seed: seed)
        await model.load()
        #expect(model.state == .failed(.notFound))
        #expect(model.fallbackURL == seed.url)
        await model.load()
        #expect(model.state.value?.id == "A1")
    }

    @Test func anotherBodyVersionIsALoadFailure() async throws {
        let json = Fixture.article.replacingOccurrences(of: #""version":1"#, with: #""version":2"#)
        #expect(json != Fixture.article)
        let transport = FakeTransport(routes: ["GET articles/A1": [.json(json)]])
        let model = ArticleViewModel(context: try context(transport), seed: seed)
        await model.load()
        #expect(model.state == .failed(.unexpectedResponse(status: 200)))
        #expect(model.title == "From the hit")
        #expect(model.fallbackURL == seed.url)
    }

    @Test func noBrowserButtonWhenNoLiveHostServesIt() async throws {
        let json = #"{"id":"A1","title":"T","language":"en","url":null,"updatedAt":"x","body":{"version":1,"blocks":[]}}"#
        let transport = FakeTransport(routes: ["GET articles/A1": [.json(json)]])
        let model = ArticleViewModel(context: try context(transport), seed: ArticleSeed(id: "A1", title: nil, url: nil))
        #expect(model.title == nil)
        await model.load()
        #expect(model.browserURL == nil)
    }
}
