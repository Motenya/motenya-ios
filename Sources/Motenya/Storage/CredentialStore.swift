import Foundation

/// The chat to reopen, and whether the visitor already gave an email.
struct ChatMemory: Codable, Sendable, Equatable {
    var number: Int?
    var emailKnown: Bool

    static let empty = ChatMemory(number: nil, emailKnown: false)
}

/// What the SDK keeps between launches, scoped by widget id: the visitor token, the identified
/// session and the last chat. Cached in memory; a Keychain failure only costs persistence.
actor CredentialStore {
    private struct StoredSession: Codable {
        let token: String
        let expiresAt: Date
    }

    private enum Slot: String, CaseIterable {
        case visitor, session, chat
    }

    private let store: any SecureStore
    private let widgetId: String
    private let now: @Sendable () -> Date
    private var cache: [Slot: Data?] = [:]

    init(store: any SecureStore, widgetId: String, now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.widgetId = widgetId
        self.now = now
    }

    // MARK: Credential

    /// The identified session while it is live, else the visitor token, else none.
    func credential() -> Credential? {
        if let session = liveSession() { return .session(session) }
        return visitorToken().map(Credential.visitor)
    }

    /// Whether a session was stored but is past its expiry (it is forgotten as a side effect).
    func dropExpiredSession() -> Bool {
        guard let session = decode(StoredSession.self, from: .session) else { return false }
        guard session.expiresAt <= now() else { return false }
        write(nil, to: .session)
        return true
    }

    func isIdentified() -> Bool { liveSession() != nil }

    // MARK: Visitor

    func visitorToken() -> String? {
        read(.visitor).flatMap { String(data: $0, encoding: .utf8) }
    }

    func setVisitorToken(_ token: String) {
        write(Data(token.utf8), to: .visitor)
    }

    /// Forgets the visitor token when it is still `token` (another call may have replaced it).
    func dropVisitorToken(ifEqualTo token: String) {
        guard visitorToken() == token else { return }
        write(nil, to: .visitor)
        write(nil, to: .chat)
    }

    // MARK: Session

    func setSession(token: String, expiresAt: Date) {
        write(encode(StoredSession(token: token, expiresAt: expiresAt)), to: .session)
        // Another contact now: the last chat was not theirs.
        write(nil, to: .chat)
    }

    func dropSession(ifEqualTo token: String) {
        guard decode(StoredSession.self, from: .session)?.token == token else { return }
        write(nil, to: .session)
        write(nil, to: .chat)
    }

    func clearSession() {
        write(nil, to: .session)
    }

    // MARK: Chat

    func chatMemory() -> ChatMemory {
        decode(ChatMemory.self, from: .chat) ?? .empty
    }

    /// The chat to reopen next time; nil = start a new conversation.
    func rememberChat(number: Int?) {
        var memory = chatMemory()
        memory.number = number
        write(encode(memory), to: .chat)
    }

    func markEmailKnown() {
        var memory = chatMemory()
        memory.emailKnown = true
        write(encode(memory), to: .chat)
    }

    // MARK: Wipe

    func wipe() {
        for slot in Slot.allCases { write(nil, to: slot) }
    }

    // MARK: Storage

    private func liveSession() -> String? {
        guard let session = decode(StoredSession.self, from: .session), session.expiresAt > now() else { return nil }
        return session.token
    }

    private func key(_ slot: Slot) -> String { Self.key(slot, widgetId: widgetId) }

    private static func key(_ slot: Slot, widgetId: String) -> String { "\(widgetId).\(slot.rawValue)" }

    /// Every key this store writes for a widget.
    static func storageKeys(widgetId: String) -> [String] {
        Slot.allCases.map { key($0, widgetId: widgetId) }
    }

    private func read(_ slot: Slot) -> Data? {
        if let cached = cache[slot] { return cached }
        let value = try? store.data(for: key(slot))
        cache[slot] = .some(value)
        return value
    }

    private func write(_ data: Data?, to slot: Slot) {
        cache[slot] = .some(data)
        do {
            if let data { try store.set(data, for: key(slot)) } else { try store.remove(key(slot)) }
        } catch {
            MotenyaLog.storage.error("Could not persist the \(slot.rawValue, privacy: .public) slot")
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from slot: Slot) -> T? {
        read(slot).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }
}
