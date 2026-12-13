import Foundation
import Testing
@testable import Motenya

@MainActor
func context(
    _ transport: FakeTransport,
    mode: String = "tickets",
    app: String = Fixture.appSettings(push: false, emailReplies: true),
    sockets: FakeSocketFactory = FakeSocketFactory([]),
    sleeper: any Sleeper = FakeSleeper(),
    preferred: [String] = ["en-US"],
    push: FakePush = FakePush(),
    defaults: UserDefaults = freshDefaults(),
    markSolved: Bool? = nil
) throws -> SupportContext {
    let runtime = try TestRuntime.make(transport: transport, sockets: sockets, sleeper: sleeper, preferred: preferred, push: push, defaults: defaults)
    let config = try JSONDecoder.widgetAPI.decode(WidgetConfig.self, from: Data(Fixture.config(mode: mode, markSolved: markSolved, app: app).utf8))
    return SupportContext(runtime: runtime, config: config)
}

@MainActor
@Suite("Support root")
struct SupportViewModelTests {
    @Test func loadsTheConfigAndPicksTheLanguage() async throws {
        let transport = FakeTransport(routes: ["GET config": [.json(Fixture.config())]])
        let runtime = try TestRuntime.make(transport: transport, preferred: ["ro-RO"])
        let model = SupportViewModel(runtime: { runtime })
        await model.load()
        guard case .ready(let context) = model.state else {
            Issue.record("Expected ready")
            return
        }
        #expect(context.language == "ro")
        #expect(context.strings.language == .ro)
        #expect(context.kbName == "Ajutor Acme")
    }

    @Test func widgetOffIsUnavailable() async throws {
        let transport = FakeTransport(routes: ["GET config": [.error(404, "unavailable")]])
        let runtime = try TestRuntime.make(transport: transport)
        let model = SupportViewModel(runtime: { runtime })
        await model.load()
        guard case .unavailable = model.state else {
            Issue.record("Expected unavailable")
            return
        }
    }

    @Test func notConfiguredFails() async {
        let model = SupportViewModel(runtime: { () throws(MotenyaError) in throw .notConfigured })
        await model.load()
        guard case .failed = model.state else {
            Issue.record("Expected failed")
            return
        }
    }
}

@MainActor
@Suite("Home")
struct HomeViewModelTests {
    @Test func debouncedSearchShowsResults() async throws {
        let transport = FakeTransport(routes: ["GET search": [.json(Fixture.search), .json(#"{"hits":[]}"#), .error(429, "rate-limited")]])
        let sleeper = FakeSleeper()
        let model = HomeViewModel(context: try context(transport, sleeper: sleeper))
        model.query = "  reset  "
        await model.searchTask?.value
        #expect(sleeper.durations == [.milliseconds(300)])
        guard case .results(let hits) = model.search else {
            Issue.record("Expected results")
            return
        }
        #expect(hits.map(\.title) == ["Reset your password"])
        #expect(transport.requests[0].url?.query == "q=reset&lang=en")

        model.query = "zzz"
        await model.searchTask?.value
        #expect(model.search == .noResults(query: "zzz"))

        model.query = "again"
        await model.searchTask?.value
        #expect(model.search == .failed(rateLimited: true))

        model.query = " "
        #expect(model.search == .idle)
    }

    @Test func typingQuicklySearchesOnce() async throws {
        let transport = FakeTransport(routes: ["GET search": [.json(Fixture.search)]])
        let model = HomeViewModel(context: try context(transport, sleeper: ParkedSleeper()))
        model.query = "r"
        model.query = "re"
        let first = model.searchTask
        model.query = "res"
        await first?.value
        #expect(transport.requests.isEmpty)
        model.searchTask?.cancel()
    }

    @Test func requestsHiddenWithoutTickets() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unreadNone)]])
        let model = HomeViewModel(context: try context(transport))
        await model.load()
        #expect(model.requests == .hidden)
        #expect(transport.routes == ["GET unread"])
    }

    @Test func requestsListedWithUnreadCount() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)], "GET tickets": [.json(Fixture.ticketPage)]])
        let context = try context(transport)
        await context.api.credentials.setVisitorToken(Token.visitor)
        let model = HomeViewModel(context: context)
        await model.load()
        #expect(model.unreadCount == 2)
        #expect(model.canForgetVisitor)
        guard case .loaded(let tickets, let cursor) = model.requests else {
            Issue.record("Expected loaded")
            return
        }
        #expect(tickets.map(\.number) == [7, 3])
        #expect(cursor == "c2")
    }

    @Test func identifiedUserAlwaysSeesTheList() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unreadNone)], "GET tickets": [.json(#"{"items":[],"nextCursor":null}"#)]])
        let context = try context(transport)
        await context.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        let model = HomeViewModel(context: context)
        await model.load()
        #expect(model.requests == .loaded([], nextCursor: nil))
        #expect(model.canForgetVisitor == false)
    }

    @Test func listFailureShows() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)], "GET tickets": [.error(500, "x")]])
        let model = HomeViewModel(context: try context(transport))
        await model.load()
        #expect(model.requests == .failed)
    }

    @Test func notYouForgetsTheVisitor() async throws {
        let transport = FakeTransport(routes: ["POST visitor/forget": [.null]])
        let context = try context(transport)
        await context.api.credentials.setVisitorToken(Token.visitor)
        let model = HomeViewModel(context: context)
        await model.forgetVisitor()
        #expect(await context.api.credentials.visitorToken() == nil)
        #expect(model.requests == .hidden)
    }
}

@MainActor
@Suite("New request")
struct NewRequestViewModelTests {
    @Test func anonymousNeedsContactAndValidatesLocally() async throws {
        let transport = FakeTransport(routes: [:])
        let model = NewRequestViewModel(context: try context(transport))
        await model.load()
        #expect(model.needsContact)
        await model.send()
        #expect(model.state == .editing(problem: "Check the email address."))
        model.email = "a@b.c"
        model.name = "Ana"
        await model.send()
        #expect(model.state == .editing(problem: "Enter a subject."))
        model.subject = "Order"
        await model.send()
        #expect(model.state == .editing(problem: "Write your message."))
        #expect(transport.requests.isEmpty)
    }

    @Test func sendsWithContactAndFiles() async throws {
        let transport = FakeTransport(routes: [
            "POST attachments": [FakeResponse(status: 201, body: Fixture.attachment)],
            "POST tickets": [.json(Fixture.created(12, visitorToken: Token.visitor))],
        ])
        let context = try context(transport)
        let model = NewRequestViewModel(context: context)
        await model.load()
        model.email = " a@b.c "
        model.name = "Ana"
        model.subject = "Order"
        model.message = "Where is it?"
        model.attachments.add(FileUpload(filename: "photo.jpg", contentType: "image/jpeg", data: Data([1, 2, 3])))
        await model.attachments.waitForUploads()
        let thread = try #require(await model.send())
        #expect(thread.ticket.number == 12)
        #expect(thread.ticket.subject == "Order")
        #expect(thread.ticket.status == .open)
        let sent = try #require(thread.messages.first)
        #expect(thread.messages.count == 1)
        #expect(sent.author == .customer)
        #expect(sent.body == .text("Where is it?"))
        #expect(sent.attachments.map(\.id) == ["att_9"])
        #expect(sent.attachments.first?.filename == "photo.jpg")
        #expect(model.state == .sending)
        let body = try #require(transport.requests.last?.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect((json["contact"] as? [String: String])?["email"] == "a@b.c")
        #expect(json["attachmentIds"] as? [String] == ["att_9"])
        #expect(await context.api.credentials.visitorToken() == Token.visitor)
        #expect(model.attachments.files.isEmpty)
    }

    @Test func visitorSkipsContactAndShowsServerProblems() async throws {
        let transport = FakeTransport(routes: ["POST tickets": [.error(400, "invalid", code: "SUBJECT_TOO_LONG", field: "subject")]])
        let context = try context(transport)
        await context.api.credentials.setVisitorToken(Token.visitor)
        let model = NewRequestViewModel(context: context)
        await model.load()
        #expect(model.needsContact == false)
        model.subject = "S"
        model.message = "M"
        #expect(await model.send() == nil)
        #expect(model.state == .editing(problem: "The subject is too long."))
    }
}

@MainActor
@Suite("Attachments")
struct AttachmentsModelTests {
    @Test func limitsAndUploadOutcomes() async {
        let model = AttachmentsModel { file in
            if file.filename == "limited" { throw MotenyaError.rateLimited(retryAfter: 60) }
            return AttachmentInfo(id: "id-\(file.filename)", filename: file.filename, contentType: file.contentType, size: file.data.count)
        }
        model.add(FileUpload(filename: "big", contentType: "x", data: Data(count: AttachmentsModel.maxBytes + 1)))
        model.add(FileUpload(filename: "limited", contentType: "x", data: Data([1])))
        for index in 0..<10 { model.add(FileUpload(filename: "f\(index)", contentType: "x", data: Data([1]))) }
        await model.waitForUploads()
        #expect(model.files.first?.status == .failed(.tooLarge))
        #expect(model.files[1].status == .failed(.rateLimited))
        #expect(model.files.last?.status == .failed(.tooMany))
        #expect(model.readyIds.count == 9)
        #expect(model.canSend == false)
        for file in model.files where file.status != .ready(AttachmentInfo(id: "id-\(file.name)", filename: file.name, contentType: "x", size: 1)) { model.remove(file.id) }
        #expect(model.canSend)
        model.clear()
        #expect(model.files.isEmpty)
    }
}

@MainActor
@Suite("Thread")
struct ThreadViewModelTests {
    @Test func loadsRepliesAndMarksResolved() async throws {
        let transport = FakeTransport(routes: [
            "GET tickets/7": [.json(Fixture.thread(7)), .json(Fixture.thread(7)), .json(Fixture.thread(7, status: "solved"))],
            "POST tickets/7/replies": [.null],
            "POST tickets/7/solve": [.null],
        ])
        let model = ThreadViewModel(context: try context(transport), number: 7)
        await model.load()
        #expect(model.thread?.messages.count == 3)
        #expect(model.canMarkResolved)
        #expect(model.canSendReply == false)
        model.replyText = "Thanks"
        await model.sendReply()
        #expect(model.replyText.isEmpty)
        #expect(model.problem == nil)
        await model.markResolved()
        #expect(model.thread?.ticket.status == .solved)
        #expect(model.canMarkResolved == false)
        #expect(transport.routes == ["GET tickets/7", "POST tickets/7/replies", "GET tickets/7", "POST tickets/7/solve", "GET tickets/7"])
    }

    @Test func offersNoResolveWhenTheTenantTurnedItOff() async throws {
        let transport = FakeTransport(routes: ["GET tickets/7": [.json(Fixture.thread(7))]])
        let model = ThreadViewModel(context: try context(transport, markSolved: false), number: 7)
        await model.load()
        #expect(model.thread != nil)
        #expect(model.canMarkResolved == false)
    }

    @Test func notFoundAndReplyProblems() async throws {
        let transport = FakeTransport(routes: [
            "GET tickets/8": [.error(404, "not-found")],
            "GET tickets/9": [.json(Fixture.thread(9))],
            "POST tickets/9/replies": [.error(429, "rate-limited")],
        ])
        let missing = ThreadViewModel(context: try context(transport), number: 8)
        await missing.load()
        #expect(missing.state == .notFound)
        let model = ThreadViewModel(context: try context(transport), number: 9)
        await model.load()
        model.replyText = "Hi"
        await model.sendReply()
        #expect(model.problem == "Too many messages. Wait a minute, then try again.")
        #expect(model.replyText == "Hi")
    }

    @Test func aJustCreatedThreadShowsWhatWasSentThenRefreshes() async throws {
        let transport = FakeTransport(routes: ["GET tickets/12": [.json(Fixture.thread(12))]])
        let message = ThreadMessage(id: "sent-12", author: .customer, createdAt: Date(), body: .text("Where is it?"), attachments: [])
        let seed = TicketThread(ticket: TicketSummary(number: 12, subject: "Order", status: .open, lastActivityAt: Date()), messages: [message])
        let model = ThreadViewModel(context: try context(transport), created: seed)
        #expect(model.isJustCreated)
        #expect(model.number == 12)
        #expect(model.state == .loaded(seed))
        await model.start()
        #expect(model.thread?.messages.count == 3)
        #expect(transport.routes == ["GET tickets/12"])
    }

    @Test func aJustCreatedThreadKeepsItsSeedWhenTheRefreshFails() async throws {
        let transport = FakeTransport(routes: ["GET tickets/12": [.error(500, "x")]])
        let message = ThreadMessage(id: "sent-12", author: .customer, createdAt: Date(), body: .text("Hi"), attachments: [])
        let seed = TicketThread(ticket: TicketSummary(number: 12, subject: "S", status: .open, lastActivityAt: Date()), messages: [message])
        let model = ThreadViewModel(context: try context(transport), created: seed)
        await model.start()
        #expect(model.state == .loaded(seed))
    }

    @Test func anOpenedThreadIsNotJustCreated() async throws {
        let model = ThreadViewModel(context: try context(FakeTransport(routes: [:])), number: 7)
        #expect(model.isJustCreated == false)
        #expect(model.state == .loading)
    }

    @Test func downloadsToAFile() async throws {
        let transport = FakeTransport(routes: ["GET attachments/att_1": [FakeResponse(status: 200, body: "PDF")]])
        let model = ThreadViewModel(context: try context(transport), number: 7)
        let url = try #require(await model.download(AttachmentInfo(id: "att_1", filename: "invoice.pdf", contentType: "application/pdf", size: 3)))
        #expect(url.lastPathComponent == "invoice.pdf")
        #expect(try Data(contentsOf: url) == Data("PDF".utf8))
    }
}

@MainActor
@Suite("Chat")
struct ChatViewModelTests {
    @Test func firstMessageStartsTheChatAndConnects() async throws {
        let socket = FakeSocket(script: [])
        let transport = FakeTransport(routes: [
            "GET availability": [.json(Fixture.availabilityLive)],
            "POST chats": [.json(Fixture.created(31, visitorToken: Token.visitor))],
            "GET tickets/31": [.json(Fixture.thread(31, messages: [Fixture.message(id: "c1", author: "customer")]))],
            "POST chat/socket": [.json(Fixture.socketTicket)],
        ])
        let model = ChatViewModel(context: try context(transport, mode: "chat", sockets: FakeSocketFactory([socket])), uptime: { 0 })
        await model.start()
        #expect(model.conversation == .new)
        #expect(model.isAway == false)
        #expect(model.canSend == false)
        model.composerText = "Hello"
        await model.send()
        #expect(model.openThread?.messages.map(\.id) == ["c1"])
        #expect(model.composerText.isEmpty)
        #expect(model.showsEmailPrompt)

        socket.push(.text(#"{"type":"hello","agentsOnline":true}"#))
        #expect(await eventually { model.link == .live })
        socket.push(.text(#"{"type":"typing","ticketNumber":31,"typing":true}"#))
        #expect(await eventually { model.teamTyping })
        socket.push(.text(#"{"type":"message","ticketNumber":31,"message":\#(Fixture.message(id: "t1", at: 1800000000000))}"#))
        #expect(await eventually { model.openThread?.messages.map(\.id) == ["c1", "t1"] })
        #expect(model.teamTyping == false)
        await model.startNewConversation()
        #expect(await model.context.api.credentials.chatMemory().number == nil)
    }

    @Test func typingIsSentThrottled() async throws {
        let socket = FakeSocket(script: [.text(#"{"type":"hello","agentsOnline":true}"#)])
        let transport = FakeTransport(routes: [
            "GET availability": [.json(Fixture.availabilityLive)],
            "GET tickets/31": [.json(Fixture.thread(31))],
            "POST chat/socket": [.json(Fixture.socketTicket)],
        ])
        let context = try context(transport, mode: "chat", sockets: FakeSocketFactory([socket]), sleeper: ParkedSleeper())
        await context.api.credentials.rememberChat(number: 31)
        let now = Clock()
        let model = ChatViewModel(context: context, uptime: { now.value })
        await model.start()
        #expect(await eventually { model.link == .live })
        model.composerText = "H"
        now.value = 1
        model.composerText = "He"
        now.value = 2.5
        model.composerText = "Hel"
        #expect(await eventually { socket.sent.count == 2 })
        #expect(socket.sent.allSatisfy { $0.contains(#""typing":true"#) })
    }

    @Test func reopensTheRememberedChatAndForgetsAMissingOne() async throws {
        let transport = FakeTransport(routes: [
            "GET availability": [.json(Fixture.availabilityAway)],
            "GET tickets/5": [.error(404, "not-found")],
        ])
        let context = try context(transport, mode: "chat")
        await context.api.credentials.rememberChat(number: 5)
        let model = ChatViewModel(context: context)
        await model.start()
        #expect(model.conversation == .new)
        #expect(model.isAway)
        #expect(await context.api.credentials.chatMemory().number == nil)
    }

    @Test func emailPromptSaves() async throws {
        let transport = FakeTransport(routes: [
            "GET availability": [.json(Fixture.availabilityAway)],
            "GET tickets/6": [.json(Fixture.thread(6))],
            "POST chat/socket": [.error(404, "unavailable")],
            "POST chat/email": [.error(400, "invalid", code: "EMAIL_INVALID", field: "email"), .null],
        ])
        let context = try context(transport, mode: "chat")
        await context.api.credentials.rememberChat(number: 6)
        let model = ChatViewModel(context: context)
        await model.start()
        #expect(model.showsEmailPrompt)
        model.emailDraft = "nope"
        await model.saveEmail()
        #expect(model.emailProblem == "Check the email address.")
        model.emailDraft = "a@b"
        await model.saveEmail()
        #expect(model.emailProblem == "Check the email address.")
        await model.saveEmail()
        #expect(model.email == .saved)
        model.dismissEmailPrompt()
        #expect(model.showsEmailPrompt == false)
    }

    @Test func identifiedUsersAreNotAskedForEmail() async throws {
        let transport = FakeTransport(routes: [
            "GET availability": [.json(Fixture.availabilityLive)],
            "GET tickets/6": [.json(Fixture.thread(6, status: "solved"))],
            "POST chat/socket": [.error(404, "unavailable")],
        ])
        let context = try context(transport, mode: "chat")
        await context.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        await context.api.credentials.rememberChat(number: 6)
        let model = ChatViewModel(context: context)
        await model.start()
        #expect(model.showsEmailPrompt == false)
        #expect(model.isConversationClosed)
    }

    @Test func refreshKeepsMessagesPushedMeanwhile() throws {
        let decoder = JSONDecoder.widgetAPI
        func message(_ id: String, _ at: Int) throws -> ThreadMessage {
            try decoder.decode(ThreadMessage.self, from: Data(Fixture.message(id: id, at: at).utf8))
        }
        let fresh = [try message("a", 1000), try message("b", 2000)]
        let current = [try message("a", 1000), try message("old", 500), try message("pushed", 3000)]
        #expect(ChatViewModel.keepingPushed(fresh, current: current).map(\.id) == ["a", "b", "pushed"])
    }
}

/// A settable monotonic time for the typing throttle.
@MainActor
private final class Clock {
    var value: TimeInterval = 0
}
