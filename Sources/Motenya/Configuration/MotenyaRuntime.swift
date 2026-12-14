import Foundation

/// Everything the SDK runs on once configured; tests build one with fakes.
struct MotenyaRuntime: Sendable {
    let configuration: MotenyaConfiguration
    let api: APIClient
    let socketFactory: any ChatSocketFactory
    let sleeper: any Sleeper
    let files: AttachmentFileCache
    let preferredLanguages: @Sendable () -> [String]
    let flags: DefaultsFlags
    let push: PushRegistrar
    let badge: BadgeController
    let pushAuthorizer: any PushAuthorizer
    /// Async rather than `@MainActor`: the iOS 16/17 runtime has no metadata for global-actor
    /// function types, and reflecting a field of one crashes there.
    let pushPromptOption: @Sendable () async -> MotenyaPushPermissionPrompt

    /// The host app's push choices, read when needed (they may change after `configure`).
    struct PushOptions: Sendable {
        let authorizer: any PushAuthorizer
        let badgeSetter: any BadgeSetter
        let badgeEnabled: @Sendable () async -> Bool
        let promptOption: @Sendable () async -> MotenyaPushPermissionPrompt
    }

    init(
        configuration: MotenyaConfiguration,
        transport: any HTTPTransport,
        store: any SecureStore,
        socketFactory: any ChatSocketFactory,
        sleeper: any Sleeper,
        push options: PushOptions,
        files: AttachmentFileCache? = nil,
        preferredLanguages: @escaping @Sendable () -> [String] = { Locale.preferredLanguages },
        defaults: UserDefaults = .standard,
        jwtSource: (@Sendable () async -> String?)?
    ) {
        self.configuration = configuration
        InstallGuard.wipeIfFirstLaunch(store: store, widgetId: configuration.widgetId, defaults: defaults)
        let changes = CredentialChangeRelay()
        let credentials = CredentialStore(store: store, widgetId: configuration.widgetId, changes: changes)
        let api = APIClient(configuration: configuration, transport: transport, credentials: credentials, jwtSource: jwtSource)
        self.api = api
        let push = PushRegistrar(api: api, badgeEnabled: options.badgeEnabled)
        self.push = push
        changes.setHandler { Task { await push.sync() } }
        badge = BadgeController(api: api, setter: options.badgeSetter, isEnabled: options.badgeEnabled)
        pushAuthorizer = options.authorizer
        pushPromptOption = options.promptOption
        self.socketFactory = socketFactory
        self.sleeper = sleeper
        self.files = files ?? AttachmentFileCache(widgetId: configuration.widgetId)
        self.preferredLanguages = preferredLanguages
        flags = DefaultsFlags(defaults: defaults)
    }

    static func live(
        _ configuration: MotenyaConfiguration,
        push options: PushOptions,
        jwtSource: @escaping @Sendable () async -> String?
    ) -> MotenyaRuntime {
        let session = URLSessionTransport.makeSession()
        return MotenyaRuntime(
            configuration: configuration,
            transport: URLSessionTransport(session: session),
            store: KeychainStore(),
            socketFactory: URLSessionChatSocketFactory(session: session),
            sleeper: TaskSleeper(),
            push: options,
            jwtSource: jwtSource
        )
    }

    /// The chat socket for the caller's open conversation.
    func makeChatConnection() -> ChatConnection {
        let api = api
        return ChatConnection(
            tickets: {
                do {
                    return .ticket(try await api.chatSocketRequest())
                } catch let error as MotenyaError {
                    switch error {
                    case .credentialsLost, .unauthenticated: return .credentialsLost
                    case .unavailable, .notFound, .forbidden: return .unavailable
                    default: return .failed
                    }
                } catch {
                    return .failed
                }
            },
            factory: socketFactory,
            sleeper: sleeper
        )
    }
}
