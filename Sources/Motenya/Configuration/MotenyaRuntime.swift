import Foundation

/// Everything the SDK runs on once configured; tests build one with fakes.
struct MotenyaRuntime: Sendable {
    let configuration: MotenyaConfiguration
    let api: APIClient
    let socketFactory: any ChatSocketFactory
    let sleeper: any Sleeper
    let files: AttachmentFileCache
    let preferredLanguages: @Sendable () -> [String]

    init(
        configuration: MotenyaConfiguration,
        transport: any HTTPTransport,
        store: any SecureStore,
        socketFactory: any ChatSocketFactory,
        sleeper: any Sleeper,
        files: AttachmentFileCache? = nil,
        preferredLanguages: @escaping @Sendable () -> [String] = { Locale.preferredLanguages },
        defaults: UserDefaults = .standard,
        jwtSource: (@Sendable () async -> String?)?
    ) {
        self.configuration = configuration
        InstallGuard.wipeIfFirstLaunch(store: store, widgetId: configuration.widgetId, defaults: defaults)
        let credentials = CredentialStore(store: store, widgetId: configuration.widgetId)
        api = APIClient(configuration: configuration, transport: transport, credentials: credentials, jwtSource: jwtSource)
        self.socketFactory = socketFactory
        self.sleeper = sleeper
        self.files = files ?? AttachmentFileCache(widgetId: configuration.widgetId)
        self.preferredLanguages = preferredLanguages
    }

    static func live(_ configuration: MotenyaConfiguration, jwtSource: @escaping @Sendable () async -> String?) -> MotenyaRuntime {
        let session = URLSessionTransport.makeSession()
        return MotenyaRuntime(
            configuration: configuration,
            transport: URLSessionTransport(session: session),
            store: KeychainStore(),
            socketFactory: URLSessionChatSocketFactory(session: session),
            sleeper: TaskSleeper(),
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
