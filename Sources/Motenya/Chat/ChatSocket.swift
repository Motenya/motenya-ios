import Foundation

enum ChatSocketEvent: Sendable, Equatable {
    case text(String)
    /// The socket is done; the stream ends after this.
    case closed(code: Int)
}

/// One WebSocket connection. Tests inject a fake.
protocol ChatSocket: Sendable {
    var events: AsyncStream<ChatSocketEvent> { get }
    func send(_ text: String) async throws
    func close(code: Int)
}

protocol ChatSocketFactory: Sendable {
    func makeSocket(for request: URLRequest) -> any ChatSocket
}

/// Waits between reconnects and between refreshes. Tests inject a fake.
protocol Sleeper: Sendable {
    func sleep(for duration: Duration) async throws
}

struct TaskSleeper: Sleeper {
    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

// MARK: - URLSession

struct URLSessionChatSocketFactory: ChatSocketFactory {
    let session: URLSession

    init(session: URLSession = URLSessionTransport.makeSession()) {
        self.session = session
    }

    func makeSocket(for request: URLRequest) -> any ChatSocket {
        URLSessionChatSocket(task: session.webSocketTask(with: request))
    }
}

/// A `URLSessionWebSocketTask` as a stream of frames ending with its close code.
final class URLSessionChatSocket: ChatSocket {
    let events: AsyncStream<ChatSocketEvent>
    private let task: URLSessionWebSocketTask
    private let receiving: Task<Void, Never>

    init(task: URLSessionWebSocketTask) {
        self.task = task
        let (stream, continuation) = AsyncStream.makeStream(of: ChatSocketEvent.self)
        events = stream
        task.resume()
        receiving = Task {
            while true {
                do {
                    switch try await task.receive() {
                    case .string(let text): continuation.yield(.text(text))
                    case .data(let data): continuation.yield(.text(String(decoding: data, as: UTF8.self)))
                    @unknown default: break
                    }
                } catch {
                    // `closeCode` is `.invalid` (0) when the connection failed without a close frame.
                    let code = task.closeCode.rawValue
                    continuation.yield(.closed(code: code == 0 ? ChatCloseCode.abnormal : code))
                    continuation.finish()
                    return
                }
            }
        }
    }

    func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    func close(code: Int) {
        task.cancel(with: URLSessionWebSocketTask.CloseCode(rawValue: code) ?? .normalClosure, reason: nil)
        receiving.cancel()
    }
}
