import Foundation
import Testing
@testable import Motenya

private let deviceToken = "0a1b2c"
private let newDeviceToken = "ffee00"

private func json(_ request: URLRequest?) throws -> [String: Any] {
    let data = try #require(request?.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func registrations(_ transport: FakeTransport) -> [URLRequest] {
    transport.requests.filter { FakeTransport.route($0) == "POST push/devices" }
}

@Suite("Push: requests")
struct PushRequestTests {
    @Test func bodies() throws {
        let builder = RequestBuilder(configuration: try TestRuntime.configuration())
        let register = try builder.request(for: .registerPushDevice(PushDeviceInput(token: deviceToken, badge: true)), credential: .visitor(Token.visitor))
        #expect(register.url?.path == "/v1/widgets/wid_test/push/devices")
        #expect(register.httpMethod == "POST")
        let body = try json(register)
        #expect(body["platform"] as? String == "ios")
        #expect(body["token"] as? String == deviceToken)
        #expect(body["badge"] as? Bool == true)
        let remove = try builder.request(for: .removePushDevice(PushTokenInput(token: deviceToken)), credential: .visitor(Token.visitor))
        #expect(remove.url?.path == "/v1/widgets/wid_test/push/devices/remove")
        #expect(try json(remove) as? [String: String] == ["token": deviceToken])
    }

    @Test func deviceTokenIsLowercaseHex() {
        #expect(Data([0x0A, 0x1B, 0x2C, 0xFF]).hexEncodedString == "0a1b2cff")
    }

    @Test func configAppSettings() throws {
        let decoder = JSONDecoder.widgetAPI
        let app = try decoder.decode(WidgetConfig.self, from: Data(Fixture.config(app: Fixture.appSettings(push: true, emailReplies: false)).utf8))
        #expect(app.pushEnabled && !app.emailsReplies)
        let website = try decoder.decode(WidgetConfig.self, from: Data(Fixture.config(app: "null").utf8))
        #expect(website.app == nil && !website.pushEnabled && !website.emailsReplies)
    }
}

@Suite("Push: registration timing")
struct PushRegistrationTests {
    private func transport(push: Bool = true) -> FakeTransport {
        FakeTransport(routes: [
            "GET config": [.json(Fixture.config(app: Fixture.appSettings(push: push, emailReplies: false)))],
            "POST push/devices": [.null],
            "POST push/devices/remove": [.null],
            "POST tickets": [.json(Fixture.created(12, visitorToken: Token.visitor))],
            "POST identify": [.json(Fixture.session)],
        ])
    }

    private let ticket = NewTicketInput(contact: ContactInput(email: "a@b.c", name: "A"), subject: "S", message: "M", language: "en", attachmentIds: [])

    @Test @MainActor func deferredUntilACredentialThenSentOnEachChange() async throws {
        let transport = transport()
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.push.setDeviceToken(deviceToken)
        #expect(transport.requests.isEmpty)

        _ = try await runtime.api.createTicket(ticket)
        #expect(await eventually { registrations(transport).count == 1 })
        let first = registrations(transport)[0]
        #expect(first.value(forHTTPHeaderField: "Authorization") == "Visitor \(Token.visitor)")
        #expect(try json(first)["token"] as? String == deviceToken)
        #expect(try json(first)["badge"] as? Bool == false)

        try await runtime.api.identify(jwt: "a.b.c")
        #expect(await eventually { registrations(transport).count == 2 })
        #expect(registrations(transport)[1].value(forHTTPHeaderField: "Authorization") == "Session \(Token.session)")

        await runtime.push.setDeviceToken(newDeviceToken)
        #expect(registrations(transport).count == 3)
        #expect(try json(registrations(transport)[2])["token"] as? String == newDeviceToken)
        #expect(transport.routes.filter { $0 == "GET config" }.count == 1)
    }

    @Test func aTokenHandedOverSignsInThroughTheProviderAndRegistersForThatUser() async throws {
        let transport = transport()
        let runtime = try TestRuntime.make(transport: transport, jwt: { "h.p.s" })
        await runtime.push.setDeviceToken(deviceToken)
        #expect(transport.routes.first == "POST identify")
        #expect(await eventually { !registrations(transport).isEmpty })
        #expect(registrations(transport).allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Session \(Token.session)" })
    }

    @Test func notSentWhilePushIsOffThenSentWhenTurnedOn() async throws {
        let transport = transport(push: false)
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.push.setDeviceToken(deviceToken)
        #expect(registrations(transport).isEmpty)
        #expect(await runtime.api.credentials.pushToken() == deviceToken)

        let on = try JSONDecoder.widgetAPI.decode(WidgetConfig.self, from: Data(Fixture.config(app: Fixture.appSettings(push: true, emailReplies: false)).utf8))
        await runtime.push.configLoaded(on)
        #expect(registrations(transport).count == 1)
    }

    @Test func badgeOptionGoesInTheRegistration() async throws {
        let transport = transport()
        let push = FakePush()
        push.badgeEnabled = true
        let runtime = try TestRuntime.make(transport: transport, push: push)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.push.setDeviceToken(deviceToken)
        #expect(try json(registrations(transport).last)["badge"] as? Bool == true)
    }

    @Test func unregisterRemovesAndForgetsTheToken() async throws {
        let transport = transport()
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.push.setDeviceToken(deviceToken)
        await runtime.push.unregister()
        #expect(transport.routes.last == "POST push/devices/remove")
        #expect(await runtime.api.credentials.pushToken() == nil)
    }

    @Test func logoutKeepsTheDeviceToken() async throws {
        let runtime = try TestRuntime.make(transport: transport())
        await runtime.api.credentials.setPushToken(deviceToken)
        await runtime.api.credentials.wipe()
        #expect(await runtime.api.credentials.pushToken() == deviceToken)
    }
}

/// Tests that use `Motenya`'s shared state, one at a time.
@MainActor
@Suite("Push: Motenya facade", .serialized)
struct PushFacadeTests {
    @Test func logoutRemovesTheRegistrationFirst() async throws {
        let transport = FakeTransport(routes: [
            "POST push/devices/remove": [.null], "POST session/end": [.null], "POST visitor/forget": [.null],
        ])
        let push = FakePush()
        push.badgeEnabled = true
        let runtime = try TestRuntime.make(transport: transport, push: push)
        await runtime.api.credentials.setPushToken(deviceToken)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        Motenya.install(runtime)
        defer { Motenya.install(nil) }
        await Motenya.logout()
        // Setting the credentials above may also have started a background registration; only the
        // logout's own calls and their order matter here.
        let logoutCalls = transport.requests.filter { !["GET config", "POST push/devices"].contains(FakeTransport.route($0)) }
        #expect(logoutCalls.map(FakeTransport.route) == ["POST push/devices/remove", "POST session/end", "POST visitor/forget"])
        #expect(logoutCalls.first?.value(forHTTPHeaderField: "Authorization") == "Session \(Token.session)")
        #expect(push.badges == [0])
    }

    @Test func recognisesOnlyThisWidgetsNotifications() throws {
        let payload: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Acme", "body": "Hi"], "thread-id": "motenya-7"],
            "motenya": ["widgetId": TestRuntime.widgetId, "ticketNumber": 7, "event": "reply"],
        ]
        #expect(Motenya.isMotenyaNotification(payload) == false)
        Motenya.install(try TestRuntime.make(transport: FakeTransport(routes: [:])))
        defer { Motenya.install(nil) }
        #expect(Motenya.isMotenyaNotification(payload))
        #expect(Motenya.isMotenyaNotification(["motenya": ["widgetId": "other", "ticketNumber": 7, "event": "reply"]]) == false)
        #expect(Motenya.isMotenyaNotification(["aps": ["alert": "x"]]) == false)
    }
}

@Suite("Push: payloads and presentation")
struct PushPayloadTests {
    @Test func parsesTheMotenyaPart() {
        let reply = MotenyaNotification.parse(["motenya": ["widgetId": "w", "ticketNumber": NSNumber(value: 7), "event": "reply"]])
        #expect(reply == MotenyaNotification(widgetId: "w", ticketNumber: 7, event: .reply))
        let status = MotenyaNotification.parse(["motenya": ["widgetId": "w", "ticketNumber": "9", "event": "status"]])
        #expect(status?.event == .status && status?.ticketNumber == 9)
    }

    @Test func rejectsOtherPayloads() {
        let payloads: [[AnyHashable: Any]] = [
            [:],
            ["motenya": "1"],
            ["motenya": ["widgetId": "w", "ticketNumber": 7]],
            ["motenya": ["widgetId": "w", "ticketNumber": 0, "event": "reply"]],
            ["motenya": ["widgetId": "", "ticketNumber": 7, "event": "reply"]],
            ["motenya": ["widgetId": "w", "ticketNumber": 7, "event": "deleted"]],
        ]
        for payload in payloads {
            #expect(MotenyaNotification.parse(payload) == nil)
        }
    }

    @Test func presentation() {
        let note = MotenyaNotification(widgetId: "w", ticketNumber: 7, event: .reply)
        #expect(PushPresentation.decide(nil, configuredWidgetId: "w", visibleTickets: [], badgeEnabled: false) == .notOurs)
        #expect(PushPresentation.decide(note, configuredWidgetId: "x", visibleTickets: [], badgeEnabled: false) == .notOurs)
        #expect(PushPresentation.decide(note, configuredWidgetId: "w", visibleTickets: [7], badgeEnabled: true) == .suppress)
        #expect(PushPresentation.decide(note, configuredWidgetId: "w", visibleTickets: [3], badgeEnabled: true) == .show(badge: true))
        #expect(PushPresentation.decide(note, configuredWidgetId: "w", visibleTickets: [], badgeEnabled: false) == .show(badge: false))
    }

    @Test @MainActor func visibleTicketsAreCounted() {
        VisibleTickets.appeared(41)
        VisibleTickets.appeared(41)
        VisibleTickets.disappeared(41)
        #expect(VisibleTickets.current.contains(41))
        VisibleTickets.disappeared(41)
        #expect(!VisibleTickets.current.contains(41))
    }
}

@MainActor
@Suite("Push: permission prompt")
struct PushPromptTests {
    private func model(_ push: FakePush, pushEnabled: Bool = true, defaults: UserDefaults = freshDefaults()) -> PushPromptModel {
        PushPromptModel(option: { push.prompt }, pushEnabled: pushEnabled, authorizer: push, flags: DefaultsFlags(defaults: defaults))
    }

    @Test func neverByDefault() async {
        let push = FakePush()
        let prompt = model(push)
        await prompt.firstSendSucceeded()
        #expect(prompt.isOffered == false)
    }

    @Test func offeredOncePerInstall() async {
        let push = FakePush()
        push.prompt = .afterFirstRequest
        let defaults = freshDefaults()
        let first = model(push, defaults: defaults)
        await first.firstSendSucceeded()
        #expect(first.isOffered)
        first.notNow()
        #expect(first.isOffered == false)
        #expect(push.authorizationRequests == 0)
        let later = model(push, defaults: defaults)
        await later.firstSendSucceeded()
        #expect(later.isOffered == false)
    }

    @Test func turnOnAsksTheSystem() async {
        let push = FakePush()
        push.prompt = .afterFirstRequest
        let prompt = model(push)
        await prompt.firstSendSucceeded()
        await prompt.turnOn()
        #expect(push.authorizationRequests == 1)
        #expect(prompt.isOffered == false)
    }

    @Test func notWhenAlreadyDecidedOrPushIsOff() async {
        let push = FakePush()
        push.prompt = .afterFirstRequest
        push.undetermined = false
        let decided = model(push)
        await decided.firstSendSucceeded()
        #expect(decided.isOffered == false)
        push.undetermined = true
        let off = model(push, pushEnabled: false)
        await off.firstSendSucceeded()
        #expect(off.isOffered == false)
    }

    @Test func onlyAfterASuccessfulFirstRequest() async throws {
        let push = FakePush()
        push.prompt = .afterFirstRequest
        let transport = FakeTransport(routes: [
            "POST tickets": [.error(500, "x"), .json(Fixture.created(3, visitorToken: Token.visitor))],
            "GET tickets/3": [.json(Fixture.thread(3))],
        ])
        let form = NewRequestViewModel(context: try context(transport, app: Fixture.appSettings(push: true, emailReplies: false), push: push))
        await form.load()
        form.email = "a@b.c"
        form.name = "A"
        form.subject = "S"
        form.message = "M"
        #expect(await form.send() == nil)
        let created = try #require(await form.send())
        let thread = ThreadViewModel(context: form.context, created: created)
        #expect(thread.pushPrompt.isOffered == false)
        await thread.start()
        #expect(thread.pushPrompt.isOffered)
    }

    @Test func notOnAThreadOpenedFromTheList() async throws {
        let push = FakePush()
        push.prompt = .afterFirstRequest
        let transport = FakeTransport(routes: ["GET tickets/3": [.json(Fixture.thread(3))]])
        let thread = ThreadViewModel(context: try context(transport, app: Fixture.appSettings(push: true, emailReplies: false), push: push), number: 3)
        await thread.start()
        #expect(thread.pushPrompt.isOffered == false)
    }

    @Test func afterAChatsFirstMessage() async throws {
        let push = FakePush()
        push.prompt = .afterFirstRequest
        let transport = FakeTransport(routes: [
            "GET availability": [.json(Fixture.availabilityLive)],
            "POST chats": [.json(Fixture.created(31, visitorToken: Token.visitor))],
            "GET tickets/31": [.json(Fixture.thread(31))],
            "POST chat/socket": [.error(404, "unavailable")],
        ])
        let chat = ChatViewModel(context: try context(transport, mode: "chat", app: Fixture.appSettings(push: true, emailReplies: false), push: push))
        await chat.start()
        chat.composerText = "Hi"
        await chat.send()
        #expect(chat.pushPrompt.isOffered)
    }
}

@MainActor
@Suite("Push: badge and email setting")
struct BadgeAndEmailTests {
    @Test func badgeFollowsUnreadOnlyWhenEnabled() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)], "GET config": [.json(Fixture.config())]])
        let push = FakePush()
        let runtime = try TestRuntime.make(transport: transport, push: push)
        await runtime.badge.refresh()
        #expect(push.badges.isEmpty)
        #expect(transport.requests.isEmpty)
        push.badgeEnabled = true
        await runtime.badge.refresh()
        #expect(push.badges == [2])
        let support = SupportViewModel(runtime: { runtime })
        await support.load()
        #expect(push.badges == [2, 2])
    }

    @Test func readingAThreadUpdatesTheBadge() async throws {
        let transport = FakeTransport(routes: ["GET tickets/7": [.json(Fixture.thread(7))], "GET unread": [.json(Fixture.unreadNone)]])
        let push = FakePush()
        push.badgeEnabled = true
        let thread = ThreadViewModel(context: try context(transport, push: push), number: 7)
        await thread.load()
        #expect(push.badges == [0])
    }

    @Test func noEmailRepliesHidesThePromptAndChangesTheWording() async throws {
        let transport = FakeTransport(routes: [
            "GET availability": [.json(Fixture.availabilityAway)],
            "GET tickets/6": [.json(Fixture.thread(6))],
            "POST chat/socket": [.error(404, "unavailable")],
        ])
        let quiet = try context(transport, mode: "chat", app: Fixture.appSettings(push: false, emailReplies: false))
        await quiet.api.credentials.rememberChat(number: 6)
        let chat = ChatViewModel(context: quiet)
        await chat.start()
        #expect(chat.showsEmailPrompt == false)
        #expect(chat.introKey == "chat.introAwayHere")
        #expect(quiet.strings.text(chat.introKey) == "Leave a message and we’ll reply here.")

        let emailing = ChatViewModel(context: try context(transport, mode: "chat", app: Fixture.appSettings(push: false, emailReplies: true)))
        await emailing.start()
        #expect(emailing.introKey == "chat.introAway")
    }
}
