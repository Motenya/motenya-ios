import Foundation
import os
import Testing
@testable import Motenya

@Suite("Chat socket messages")
struct ChatMessageTests {
    @Test func parsesEveryServerMessage() throws {
        #expect(ChatServerMessage.parse(#"{"type":"hello","agentsOnline":true}"#) == .hello(agentsOnline: true))
        #expect(ChatServerMessage.parse(#"{"type":"agents","online":false}"#) == .agents(online: false))
        #expect(ChatServerMessage.parse(#"{"type":"typing","ticketNumber":4,"typing":true}"#) == .typing(ticketNumber: 4, typing: true))
        let message = try #require(ChatServerMessage.parse(#"{"type":"message","ticketNumber":4,"message":\#(Fixture.message(id: "m9"))}"#))
        guard case .message(4, let pushed) = message else {
            Issue.record("Expected a message")
            return
        }
        #expect(pushed.id == "m9")
        #expect(pushed.body == .text("Hello"))
    }

    @Test(arguments: [
        "not json",
        #"{"type":"party"}"#,
        #"{"type":"hello"}"#,
        #"{"type":"typing","ticketNumber":"4","typing":true}"#,
        #"{"type":"message","ticketNumber":4,"message":{"id":1}}"#,
        "[]",
    ])
    func ignoresAnythingElse(_ frame: String) {
        #expect(ChatServerMessage.parse(frame) == nil)
    }

    @Test func typingFrameJSON() throws {
        let data = Data(ChatTypingFrame(ticketNumber: 4, typing: true).json.utf8)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["type"] as? String == "typing")
        #expect(object["ticketNumber"] as? Int == 4)
        #expect(object["typing"] as? Bool == true)
    }
}

@Suite("Chat connection: reconnect and close codes")
struct ChatConnectionTests {
    /// Ticket outcomes in order, then `.unavailable` so the loop ends; and how many were asked for.
    private func tickets(_ outcomes: [ChatConnection.TicketOutcome]) -> (@Sendable () async -> ChatConnection.TicketOutcome, OSAllocatedUnfairLock<Int>) {
        let count = OSAllocatedUnfairLock(initialState: 0)
        return ({
            let index = count.withLock { value in
                defer { value += 1 }
                return value
            }
            return index < outcomes.count ? outcomes[index] : .unavailable
        }, count)
    }

    private static let ticket = ChatConnection.TicketOutcome.ticket(URLRequest(url: URL(staticString: "wss://w.test/chat?ticket=t")))

    /// Every event until the connection is over.
    private func collect(_ connection: ChatConnection) async -> [ChatConnection.Event] {
        var events: [ChatConnection.Event] = []
        for await event in connection.events { events.append(event) }
        return events
    }

    @Test func helloGoesLiveAndAccessEndedStops() async {
        let socket = FakeSocket(script: [.text(#"{"type":"hello","agentsOnline":true}"#), .closed(code: ChatCloseCode.accessEnded)])
        let sleeper = FakeSleeper()
        let (source, count) = tickets([Self.ticket])
        let connection = ChatConnection(tickets: source, factory: FakeSocketFactory([socket]), sleeper: sleeper)
        await connection.start()
        let events = await collect(connection)
        #expect(events == [.link(.connecting), .link(.live), .message(.hello(agentsOnline: true)), .link(.down)])
        #expect(sleeper.durations.isEmpty)
        #expect(count.withLock { $0 } == 1)
    }

    @Test func expiredReopensAtOnce() async {
        let first = FakeSocket(script: [.text(#"{"type":"hello","agentsOnline":false}"#), .closed(code: ChatCloseCode.expired)])
        let second = FakeSocket(script: [.closed(code: ChatCloseCode.accessEnded)])
        let sleeper = FakeSleeper()
        let (source, count) = tickets([Self.ticket, Self.ticket])
        let connection = ChatConnection(tickets: source, factory: FakeSocketFactory([first, second]), sleeper: sleeper)
        await connection.start()
        let events = await collect(connection)
        #expect(events.filter { $0 == .link(.connecting) }.count == 2)
        #expect(sleeper.durations.isEmpty)
        #expect(count.withLock { $0 } == 2)
    }

    @Test func failuresBackOffAndTheLastDelayRepeats() async {
        let failures = Array(repeating: ChatConnection.TicketOutcome.failed, count: 7)
        let sleeper = FakeSleeper()
        let (source, _) = tickets(failures)
        let connection = ChatConnection(tickets: source, factory: FakeSocketFactory([]), sleeper: sleeper)
        await connection.start()
        _ = await collect(connection)
        #expect(sleeper.durations == [.seconds(1), .seconds(3), .seconds(10), .seconds(30), .seconds(60), .seconds(60), .seconds(60)])
    }

    @Test func abnormalCloseBacksOffAndHelloResetsTheCount() async {
        let sockets = [
            FakeSocket(script: [.closed(code: ChatCloseCode.abnormal)]),
            FakeSocket(script: [.closed(code: ChatCloseCode.abnormal)]),
            FakeSocket(script: [.text(#"{"type":"hello","agentsOnline":true}"#), .closed(code: ChatCloseCode.abnormal)]),
            FakeSocket(script: [.closed(code: ChatCloseCode.accessEnded)]),
        ]
        let sleeper = FakeSleeper()
        let (source, _) = tickets(Array(repeating: Self.ticket, count: 4))
        let connection = ChatConnection(tickets: source, factory: FakeSocketFactory(sockets), sleeper: sleeper)
        await connection.start()
        _ = await collect(connection)
        #expect(sleeper.durations == [.seconds(1), .seconds(3), .seconds(1)])
    }

    @Test func credentialsLostStops() async {
        let (source, _) = tickets([.credentialsLost])
        let connection = ChatConnection(tickets: source, factory: FakeSocketFactory([]), sleeper: FakeSleeper())
        await connection.start()
        let events = await collect(connection)
        #expect(events == [.link(.connecting), .link(.off), .credentialsLost])
    }

    @Test func typingIsSentOnlyWhileLive() async throws {
        let socket = FakeSocket(script: [])
        let (source, _) = tickets([Self.ticket])
        let connection = ChatConnection(tickets: source, factory: FakeSocketFactory([socket]), sleeper: FakeSleeper())
        await connection.send(ChatTypingFrame(ticketNumber: 1, typing: true))
        await connection.start()
        var iterator = connection.events.makeAsyncIterator()
        #expect(await iterator.next() == .link(.connecting))
        socket.push(.text(#"{"type":"hello","agentsOnline":true}"#))
        #expect(await iterator.next() == .link(.live))
        await connection.send(ChatTypingFrame(ticketNumber: 1, typing: true))
        #expect(socket.sent == [ChatTypingFrame(ticketNumber: 1, typing: true).json])
        await connection.stop()
        #expect(socket.closedWith == ChatCloseCode.normal)
    }
}

@Suite("Typing throttle")
struct TypingThrottleTests {
    @Test func atMostOneTruePerTwoSeconds() {
        var throttle = TypingThrottle()
        let sends = [0, 1, 1.99, 2, 3].map { throttle.keystroke(at: $0) }
        #expect(sends == [true, false, false, true, false])
    }

    @Test func falseOnceWhenStopped() {
        var throttle = TypingThrottle()
        let beforeTyping = throttle.stop()
        _ = throttle.keystroke(at: 10)
        let first = throttle.stop()
        let second = throttle.stop()
        let again = throttle.keystroke(at: 10.5)
        #expect([beforeTyping, first, second, again] == [false, true, false, true])
    }
}
