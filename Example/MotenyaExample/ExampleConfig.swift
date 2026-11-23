import Foundation

/// `Config.local.plist` (gitignored; copy `Config.example.plist`): the widget to talk to.
struct ExampleConfig: Decodable {
    let widgetId: String
    let appKey: String
    /// Defaults to production; `https://widget.motenya.ro` for dev. A string: plists have no URL type.
    let baseURLString: String?
    let language: String?
    /// A JWT signed by your backend, to try `Motenya.identify(jwt:)`; leave empty to stay anonymous.
    let identityJWT: String?

    enum CodingKeys: String, CodingKey {
        case widgetId = "WidgetId"
        case appKey = "AppKey"
        case baseURLString = "BaseURL"
        case language = "Language"
        case identityJWT = "IdentityJWT"
    }

    var baseURL: URL? { baseURLString.flatMap { $0.isEmpty ? nil : URL(string: $0) } }

    enum LoadError: Error, CustomStringConvertible {
        case missing
        case unreadable

        var description: String {
            switch self {
            case .missing: "Copy Example/MotenyaExample/Config.example.plist to Config.local.plist and fill in the widget id and app key."
            case .unreadable: "Config.local.plist could not be read."
            }
        }
    }

    static func load() throws -> ExampleConfig {
        guard let url = Bundle.main.url(forResource: "Config.local", withExtension: "plist") else { throw LoadError.missing }
        do {
            return try PropertyListDecoder().decode(ExampleConfig.self, from: Data(contentsOf: url))
        } catch {
            throw LoadError.unreadable
        }
    }
}
