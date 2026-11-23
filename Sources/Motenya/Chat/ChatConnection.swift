import Foundation

/// The open chat's WebSocket (mirrors motenya-widget `src/ui/chat-socket.ts`). It is opened with a
/// single-use ticket from `POST chat/socket`. After its hour (4001) it opens again at once; after a
/// failure it tries again with backoff while the caller polls the conversation; once access ends
/// (4003), or the API no longer takes the caller, it stops.
actor ChatConnection {
    /// Waits before each try after a failure, the last repeated.
    static let reconnectDelays: [Duration] = [.seconds(1), .seconds(3), .seconds(10), .seconds(30), .seconds(60)]

    enum Link: Sendable, Equatable {
        case off, connecting, live, down
    }

    enum TicketOutcome: Sendable {
        case ticket(URLRequest)
        /// Chat cannot be opened for this caller (widget off, no conversation): stop asking.
        case unavailable
        case failed
        /// The API no longer takes the caller's credential.
        case credentialsLost
    }

    enum Event: Sendable, Equatable {
        case link(Link)
        case message(ChatServerMessage)
        case credentialsLost
    }

    nonisolated let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private let tickets: @Sendable () async -> TicketOutcome
    private let factory: any ChatSocketFactory
    private let sleeper: any Sleeper
    private var runner: Task<Void, Never>?
    private var socket: (any ChatSocket)?
    private var isLive = false
    private var failures = 0

    init(tickets: @escaping @Sendable () async -> TicketOutcome, factory: any ChatSocketFactory, sleeper: any Sleeper) {
        self.tickets = tickets
        self.factory = factory
        self.sleeper = sleeper
        (events, continuation) = AsyncStream.makeStream(of: Event.self)
    }

    func start() {
        guard runner == nil else { return }
        runner = Task {
            await self.run()
            // Over for good (access ended, chat unavailable, credentials lost, or stopped).
            self.continuation.finish()
        }
    }

    func stop() {
        runner?.cancel()
        runner = nil
        socket?.close(code: ChatCloseCode.normal)
        socket = nil
        isLive = false
        continuation.yield(.link(.off))
        continuation.finish()
    }

    /// Sent only while the socket is live; dropped otherwise, as typing is ephemeral.
    func send(_ frame: ChatTypingFrame) async {
        guard isLive, let socket else { return }
        try? await socket.send(frame.json)
    }

    // MARK: Loop

    private func run() async {
        while !Task.isCancelled {
            continuation.yield(.link(.connecting))
            let outcome = await tickets()
            if Task.isCancelled { return }
            switch outcome {
            case .credentialsLost:
                continuation.yield(.link(.off))
                continuation.yield(.credentialsLost)
                return
            case .unavailable:
                continuation.yield(.link(.down))
                return
            case .failed:
                guard await backOff() else { return }
            case .ticket(let request):
                let code = await pump(factory.makeSocket(for: request))
                if Task.isCancelled { return }
                switch code {
                case ChatCloseCode.accessEnded:
                    continuation.yield(.link(.down))
                    return
                case ChatCloseCode.expired:
                    failures = 0
                default:
                    guard await backOff() else { return }
                }
            }
        }
    }

    /// Reads the socket until it closes; its close code.
    private func pump(_ newSocket: any ChatSocket) async -> Int {
        socket = newSocket
        defer {
            socket = nil
            isLive = false
        }
        for await event in newSocket.events {
            switch event {
            case .closed(let code):
                return code
            case .text(let text):
                guard let message = ChatServerMessage.parse(text) else { continue }
                if case .hello = message {
                    failures = 0
                    isLive = true
                    continuation.yield(.link(.live))
                }
                continuation.yield(.message(message))
            }
        }
        return ChatCloseCode.abnormal
    }

    /// Whether to try again (false once stopped).
    private func backOff() async -> Bool {
        continuation.yield(.link(.down))
        let delay = Self.reconnectDelays[min(failures, Self.reconnectDelays.count - 1)]
        failures += 1
        do {
            try await sleeper.sleep(for: delay)
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}
