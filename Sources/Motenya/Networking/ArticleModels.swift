import Foundation

// An article drawn natively (mirrors motenya-data-plane `src/widget-api/types.ts`, `WidgetArticle`;
// docs/plan/kb/82-native-articles.md). Blocks, inlines, marks or link targets this version does
// not know, or cannot read, are skipped one by one: the rest of the article still shows.

struct WidgetArticle: Decodable, Sendable, Equatable {
    /// The only block format this version draws.
    static let bodyVersion = 1

    let id: String
    let title: String
    let language: String
    /// On the KB's canonical host; nil when no live host serves it.
    let url: URL?
    let blocks: [ArticleBlock]

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        language = try container.decodeIfPresent(String.self, forKey: .language) ?? ""
        url = (try? container.decodeIfPresent(String.self, forKey: .url)).flatMap { $0.flatMap(URL.init(string:)) }
        let body = try container.nestedContainer(keyedBy: BodyKeys.self, forKey: .body)
        // Another version is a breaking change: the article fails to load rather than drawing wrongly.
        let version = try body.decode(Int.self, forKey: .version)
        guard version == Self.bodyVersion else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: body, debugDescription: "Unsupported body version \(version)")
        }
        blocks = try body.decodeLossy(ArticleBlock.self, forKey: .blocks)
    }

    private enum CodingKeys: String, CodingKey { case id, title, language, url, body }
    private enum BodyKeys: String, CodingKey { case version, blocks }
}

indirect enum ArticleBlock: Decodable, Sendable, Equatable {
    case heading(level: Int, inlines: [ArticleInline])
    case paragraph([ArticleInline])
    case list(ordered: Bool, start: Int, items: [ArticleListItem])
    case quote([ArticleBlock])
    case code(language: String?, text: String)
    case table(align: [ArticleAlign], header: [[ArticleInline]], rows: [[[ArticleInline]]])
    case image(url: URL, alt: String, title: String?)
    case video(url: URL, thumbnailURL: URL, title: String?)
    case divider

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "heading":
            let level = try container.decode(Int.self, forKey: .level)
            self = .heading(level: min(max(level, 1), 6), inlines: try container.decodeLossy(ArticleInline.self, forKey: .inlines))
        case "paragraph":
            self = .paragraph(try container.decodeLossy(ArticleInline.self, forKey: .inlines))
        case "list":
            self = .list(
                ordered: try container.decode(Bool.self, forKey: .ordered),
                start: try container.decodeIfPresent(Int.self, forKey: .start) ?? 1,
                items: try container.decodeLossy(ArticleListItem.self, forKey: .items)
            )
        case "quote":
            self = .quote(try container.decodeLossy(ArticleBlock.self, forKey: .blocks))
        case "code":
            self = .code(language: try container.decodeIfPresent(String.self, forKey: .language), text: try container.decode(String.self, forKey: .text))
        case "table":
            let header = try container.decode([Lossy<[Lossy<ArticleInline>]>].self, forKey: .header).map(\.cell)
            let rows = try container.decode([Lossy<[Lossy<[Lossy<ArticleInline>]>]>].self, forKey: .rows).compactMap(\.value)
            self = .table(
                align: try container.decodeIfPresent([Lossy<ArticleAlign>].self, forKey: .align)?.map { $0.value ?? .none } ?? [],
                header: header,
                rows: rows.map { $0.map(\.cell) }
            )
        case "image":
            self = .image(url: try container.decode(URL.self, forKey: .url), alt: try container.decodeIfPresent(String.self, forKey: .alt) ?? "", title: try container.decodeIfPresent(String.self, forKey: .title))
        case "video":
            self = .video(
                url: try container.decode(URL.self, forKey: .url),
                thumbnailURL: try container.decode(URL.self, forKey: .thumbnailUrl),
                title: try container.decodeIfPresent(String.self, forKey: .title)
            )
        case "divider":
            self = .divider
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown block type \(type)")
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type, level, inlines, ordered, start, items, blocks, language, text, align, header, rows, url, alt, title, thumbnailUrl
    }
}

/// A table column's alignment; `none` when the Markdown set none.
enum ArticleAlign: String, Decodable, Sendable, Equatable {
    case left, center, right
    case none

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = container.decodeNil() ? .none : ArticleAlign(rawValue: try container.decode(String.self)) ?? .none
    }
}

struct ArticleListItem: Decodable, Sendable, Equatable {
    /// nil for a plain item, true/false for a task-list item.
    let checked: Bool?
    let blocks: [ArticleBlock]

    init(checked: Bool?, blocks: [ArticleBlock]) {
        self.checked = checked
        self.blocks = blocks
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        checked = try? container.decodeIfPresent(Bool.self, forKey: .checked)
        blocks = try container.decodeLossy(ArticleBlock.self, forKey: .blocks)
    }

    private enum CodingKeys: String, CodingKey { case checked, blocks }
}

enum ArticleMark: String, Decodable, Sendable, Equatable {
    case bold, italic, strike, code
}

enum ArticleInline: Decodable, Sendable, Equatable {
    case text(String, marks: Set<ArticleMark>)
    case lineBreak
    /// `target` is nil for a kind of link this version does not know: its text still shows.
    case link(target: ArticleLinkTarget?, inlines: [ArticleInline])

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "text":
            let marks = try container.decodeIfPresent([Lossy<ArticleMark>].self, forKey: .marks) ?? []
            self = .text(try container.decode(String.self, forKey: .text), marks: Set(marks.compactMap(\.value)))
        case "break":
            self = .lineBreak
        case "link":
            self = .link(target: try? container.decode(ArticleLinkTarget.self, forKey: .target), inlines: try container.decodeLossy(ArticleInline.self, forKey: .inlines))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown inline type \(type)")
        }
    }

    private enum CodingKeys: String, CodingKey { case type, text, marks, target, inlines }
}

enum ArticleLinkTarget: Decodable, Sendable, Equatable, Hashable {
    /// An article of the same KB: opened in the article screen.
    case article(id: String, url: URL?)
    /// A document download.
    case file(url: URL, name: String)
    /// Anything else (`http(s):`, `mailto:`, `tel:`), opened outside.
    case web(url: URL)

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "article":
            let url = (try? container.decodeIfPresent(String.self, forKey: .url)).flatMap { $0.flatMap(URL.init(string:)) }
            self = .article(id: try container.decode(String.self, forKey: .articleId), url: url)
        case "file":
            self = .file(url: try container.decode(URL.self, forKey: .url), name: try container.decodeIfPresent(String.self, forKey: .name) ?? "")
        case "web":
            self = .web(url: try container.decode(URL.self, forKey: .url))
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "Unknown link kind \(kind)")
        }
    }

    private enum CodingKeys: String, CodingKey { case kind, articleId, url, name }
}

/// One element of an array, nil when it could not be read. Never throws, so the array's other
/// elements still decode.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

private extension Lossy where Value == [Lossy<ArticleInline>] {
    /// A table cell: its readable inlines, empty when the cell itself was unreadable.
    var cell: [ArticleInline] { value?.compactMap(\.value) ?? [] }
}

extension KeyedDecodingContainer {
    /// The array's readable elements; an absent or null array is empty.
    func decodeLossy<Element: Decodable>(_ type: Element.Type, forKey key: Key) throws -> [Element] {
        (try decodeIfPresent([Lossy<Element>].self, forKey: key) ?? []).compactMap(\.value)
    }
}
