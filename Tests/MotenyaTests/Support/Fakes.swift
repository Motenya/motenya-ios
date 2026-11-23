import Foundation
import os
@testable import Motenya

/// A canned HTTP answer.
struct FakeResponse: Sendable {
    var status: Int
    var body: String
    var headers: [String: String] = [:]

    static func json(_ body: String, status: Int = 200) -> FakeResponse {
        FakeResponse(status: status, body: body)
    }

    static func error(_ status: Int, _ error: String, code: String? = nil, field: String? = nil, headers: [String: String] = [:]) -> FakeResponse {
        let code = code.map { #","code":"\#($0)""# } ?? ""
        let field = field.map { #","field":"\#($0)""# } ?? ""
        return FakeResponse(status: status, body: #"{"error":"\#(error)"\#(code)\#(field)}"#, headers: headers)
    }

    static let null = FakeResponse(status: 200, body: "null")
    /// The transport throws, as URLSession does without a network.
    static let offline = FakeResponse(status: 0, body: "")
}

/// Records every request and answers from a route handler (`"GET tickets/7"` style keys) or a queue.
final class FakeTransport: HTTPTransport {
    typealias Handler = @Sendable (_ route: String, _ request: URLRequest) -> FakeResponse

    private let state: OSAllocatedUnfairLock<[URLRequest]> = OSAllocatedUnfairLock(initialState: [])
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    /// Answers by route, each route's answers in order, the last repeated.
    convenience init(routes: [String: [FakeResponse]]) {
        let counters = OSAllocatedUnfairLock(initialState: [String: Int]())
        self.init { route, _ in
            guard let answers = routes[route], !answers.isEmpty else {
                return .error(404, "not-found")
            }
            let index = counters.withLock { counts in
                let index = counts[route, default: 0]
                counts[route] = index + 1
                return index
            }
            return answers[min(index, answers.count - 1)]
        }
    }

    var requests: [URLRequest] { state.withLock { $0 } }
    var routes: [String] { requests.map(Self.route) }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        state.withLock { $0.append(request) }
        let answer = handler(Self.route(request), request)
        if answer.status == FakeResponse.offline.status { throw URLError(.notConnectedToInternet) }
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers) else {
            throw URLError(.badURL)
        }
        return (Data(answer.body.utf8), response)
    }

    /// `POST tickets/7/replies`: the method and the path after the widget id.
    static func route(_ request: URLRequest) -> String {
        let path = request.url?.path ?? ""
        let marker = "/v1/widgets/"
        guard let range = path.range(of: marker) else { return path }
        let rest = path[range.upperBound...].split(separator: "/", maxSplits: 1)
        return "\(request.httpMethod ?? "GET") \(rest.count > 1 ? String(rest[1]) : "")"
    }
}

/// Returns at once and records each wait.
final class FakeSleeper: Sleeper {
    private let waits = OSAllocatedUnfairLock(initialState: [Duration]())

    var durations: [Duration] { waits.withLock { $0 } }

    func sleep(for duration: Duration) async throws {
        waits.withLock { $0.append(duration) }
        try Task.checkCancellation()
        await Task.yield()
    }
}

/// Never returns until cancelled: for loops the test should not drive.
struct ParkedSleeper: Sleeper {
    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: .seconds(3600))
    }
}

/// A socket that plays scripted events, then stays open until closed.
final class FakeSocket: ChatSocket {
    let events: AsyncStream<ChatSocketEvent>
    private let continuation: AsyncStream<ChatSocketEvent>.Continuation
    private let state = OSAllocatedUnfairLock(initialState: (sent: [String](), closedWith: Int?.none))

    init(script: [ChatSocketEvent]) {
        (events, continuation) = AsyncStream.makeStream(of: ChatSocketEvent.self)
        for event in script {
            continuation.yield(event)
            if case .closed = event { continuation.finish() }
        }
    }

    var sent: [String] { state.withLock { $0.sent } }
    var closedWith: Int? { state.withLock { $0.closedWith } }

    func push(_ event: ChatSocketEvent) { continuation.yield(event) }

    func send(_ text: String) async throws {
        state.withLock { $0.sent.append(text) }
    }

    func close(code: Int) {
        state.withLock { $0.closedWith = code }
        continuation.finish()
    }
}

/// Hands out the given sockets in order (then sockets that close at once) and records requests.
final class FakeSocketFactory: ChatSocketFactory {
    private let state: OSAllocatedUnfairLock<(sockets: [FakeSocket], requests: [URLRequest])>

    init(_ sockets: [FakeSocket]) {
        state = OSAllocatedUnfairLock(initialState: (sockets, []))
    }

    var requests: [URLRequest] { state.withLock { $0.requests } }

    func makeSocket(for request: URLRequest) -> any ChatSocket {
        state.withLock { state in
            state.requests.append(request)
            return state.sockets.isEmpty ? FakeSocket(script: [.closed(code: ChatCloseCode.accessEnded)]) : state.sockets.removeFirst()
        }
    }
}

enum TestRuntime {
    static let widgetId = "wid_test"
    static let appKey = "mak_secret"

    static func configuration(language: String? = nil) throws -> MotenyaConfiguration {
        try MotenyaConfiguration(widgetId: widgetId, appKey: appKey, baseURL: URL(staticString: "https://widget.example.test"), language: language)
    }

    static func make(
        transport: FakeTransport,
        store: InMemorySecureStore = InMemorySecureStore(),
        sockets: FakeSocketFactory = FakeSocketFactory([]),
        sleeper: any Sleeper = FakeSleeper(),
        language: String? = nil,
        preferred: [String] = ["en-US"],
        push: FakePush = FakePush(),
        defaults: UserDefaults = freshDefaults(),
        jwt: (@Sendable () async -> String?)? = nil
    ) throws -> MotenyaRuntime {
        MotenyaRuntime(
            configuration: try configuration(language: language),
            transport: transport,
            store: store,
            socketFactory: sockets,
            sleeper: sleeper,
            push: push.options,
            files: AttachmentFileCache(widgetId: widgetId, root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            preferredLanguages: { preferred },
            defaults: defaults,
            jwtSource: jwt
        )
    }
}

/// The system's notification permission and badge, faked; the host app's options, settable.
final class FakePush: PushAuthorizer, BadgeSetter {
    private struct State {
        var undetermined = true
        var requests = 0
        var badges: [Int] = []
        var badgeEnabled = false
        var prompt = MotenyaPushPermissionPrompt.never
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var undetermined: Bool {
        get { state.withLock { $0.undetermined } }
        set { state.withLock { $0.undetermined = newValue } }
    }
    var badgeEnabled: Bool {
        get { state.withLock { $0.badgeEnabled } }
        set { state.withLock { $0.badgeEnabled = newValue } }
    }
    var prompt: MotenyaPushPermissionPrompt {
        get { state.withLock { $0.prompt } }
        set { state.withLock { $0.prompt = newValue } }
    }
    var authorizationRequests: Int { state.withLock { $0.requests } }
    var badges: [Int] { state.withLock { $0.badges } }

    func isUndetermined() async -> Bool { undetermined }
    func requestAndRegister() async { state.withLock { $0.requests += 1 } }
    func setBadgeCount(_ count: Int) async { state.withLock { $0.badges.append(count) } }

    var options: MotenyaRuntime.PushOptions {
        MotenyaRuntime.PushOptions(
            authorizer: self,
            badgeSetter: self,
            badgeEnabled: { [self] in badgeEnabled },
            promptOption: { [self] in prompt }
        )
    }
}

/// An empty UserDefaults suite of its own, so tests never touch `.standard`.
func freshDefaults() -> UserDefaults {
    let name = "app.motenya.sdk.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name) ?? .standard
    defaults.removePersistentDomain(forName: name)
    return defaults
}

/// Polls `condition` until it holds or a second passes.
@MainActor
func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
    for _ in 0..<200 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await condition()
}

/// 43-character tokens, shaped like the API's.
enum Token {
    static let visitor = String(repeating: "v", count: 43)
    static let session = String(repeating: "s", count: 43)
    static let renewed = String(repeating: "r", count: 43)
}
