import Foundation

/// The Motenya support SDK.
///
/// ```swift
/// try Motenya.configure(widgetId: "wid_…", appKey: "mak_…")
/// Motenya.jwtProvider = { try await myBackend.motenyaJWT() }
/// try await Motenya.identify(jwt: jwt)
/// ```
@MainActor
public enum Motenya {
    static private(set) var runtime: MotenyaRuntime? {
        didSet {
            let widgetId = runtime?.configuration.widgetId
            configuredWidgetId.withLock { $0 = widgetId }
        }
    }

    /// Called when the SDK needs an identified session: there is none yet, the stored one expired,
    /// or the API ended it. Return a fresh JWT signed by your backend with the widget's identity
    /// secret, or throw when nobody is signed in.
    public static var jwtProvider: (@Sendable () async throws -> String)?

    /// Keep the app icon badge equal to the unread count (push registrations then ask for badges).
    /// When false (the default) the SDK never touches the badge.
    public static var showsUnreadBadge = false

    /// Whether support offers to turn on notifications after the user's first request or chat.
    public static var pushPermissionPrompt: MotenyaPushPermissionPrompt = .never

    /// A token handed over before `configure(…)`, registered once configured.
    static var pendingDeviceToken: String?

    /// Call once at app start. `language` overrides the device's language for content and UI.
    public static func configure(
        widgetId: String,
        appKey: String,
        baseURL: URL = Motenya.productionBaseURL,
        language: String? = nil
    ) throws(MotenyaError) {
        let configuration = try MotenyaConfiguration(widgetId: widgetId, appKey: appKey, baseURL: baseURL, language: language)
        let runtime = MotenyaRuntime.live(configuration, push: livePushOptions, jwtSource: { await providedJWT() })
        self.runtime = runtime
        if let token = pendingDeviceToken {
            pendingDeviceToken = nil
            Task { await runtime.push.setDeviceToken(token) }
        }
    }

    /// Signs the user in with a JWT from your backend (claims `user_id` and/or `email`, optional
    /// `name`, `exp`), replacing any session.
    public static func identify(jwt: String) async throws(MotenyaError) {
        let runtime = try requireRuntime()
        do {
            try await runtime.api.identify(jwt: jwt)
        } catch {
            throw MotenyaError.wrapping(error)
        }
    }

    /// Removes this device's push registration, ends the session and forgets the anonymous visitor
    /// on the server, then wipes the tokens, the remembered chat and downloaded files from this
    /// device. The APNs device token is kept, for whoever uses support next.
    public static func logout() async {
        guard let runtime else { return }
        await runtime.push.removeRegistration()
        await runtime.api.logout()
        runtime.files.wipe()
        await runtime.badge.clear()
    }

    /// The user's requests with a team reply they have not opened yet.
    public static func unreadCount() async throws(MotenyaError) -> MotenyaUnread {
        let runtime = try requireRuntime()
        do {
            let answer = try await runtime.api.unread()
            return MotenyaUnread(count: answer.count, hasTickets: answer.hasTickets)
        } catch {
            throw MotenyaError.wrapping(error)
        }
    }

    // MARK: Internal

    static func install(_ runtime: MotenyaRuntime?) {
        self.runtime = runtime
    }

    static func requireRuntime() throws(MotenyaError) -> MotenyaRuntime {
        guard let runtime else { throw .notConfigured }
        return runtime
    }

    private static func providedJWT() async -> String? {
        guard let jwtProvider else { return nil }
        return try? await jwtProvider()
    }
}

/// The answer to `Motenya.unreadCount()`.
public struct MotenyaUnread: Sendable, Equatable {
    /// Requests with a team reply the user has not opened.
    public let count: Int
    /// Whether the user has any request at all.
    public let hasTickets: Bool

    public init(count: Int, hasTickets: Bool) {
        self.count = count
        self.hasTickets = hasTickets
    }
}

/// Where the support UI opens.
public enum MotenyaEntryPoint: Sendable, Hashable {
    /// Search, the main action and the user's requests.
    case home
    /// The request form (tickets mode); the chat in chat mode.
    case newRequest
    /// The chat (chat mode); the request form in tickets mode.
    case chat
    /// One of the user's requests.
    case ticket(number: Int)
}
