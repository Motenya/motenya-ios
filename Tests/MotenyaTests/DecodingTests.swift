import Foundation
import Testing
@testable import Motenya

@Suite("Decoding the API's answers")
struct DecodingTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder.widgetAPI.decode(type, from: Data(json.utf8))
    }

    @Test func config() throws {
        let config = try decode(WidgetConfig.self, Fixture.config(mode: "chat"))
        #expect(config.mode == .chat)
        #expect(config.kb.defaultLanguage == "en")
        #expect(config.kb.names.map(\.name) == ["Acme Help", "Ajutor Acme"])
        #expect(config.supportUrl?.absoluteString == "https://help.acme.test/support")
        #expect(config.marksResolved)
        #expect(try decode(WidgetConfig.self, Fixture.config(markSolved: false)).marksResolved == false)
        // An older API still sends the widget's look; it is ignored.
        let older = ##"{"kb":{"defaultLanguage":"en","names":[]},"look":{"accent":"#0055ff","position":"bottom-right"},"supportUrl":null,"mode":"tickets","officeHours":null,"app":null}"##
        #expect(try decode(WidgetConfig.self, older).marksResolved)
    }

    @Test func searchKeepsOnlyHTTPSHits() throws {
        let results = try decode(SearchResults.self, Fixture.search)
        #expect(results.hits.count == 1)
        #expect(results.hits[0].snippet == [SnippetSegment(text: "How to ", highlighted: false), SnippetSegment(text: "reset", highlighted: true)])
    }

    @Test func createdTicket() throws {
        #expect(try decode(CreatedTicket.self, Fixture.created(5, visitorToken: "t")) == CreatedTicket(number: 5, visitorToken: "t"))
        #expect(try decode(CreatedTicket.self, Fixture.created(5, visitorToken: nil)).visitorToken == nil)
    }

    @Test func ticketPage() throws {
        let page = try decode(TicketPage.self, Fixture.ticketPage)
        #expect(page.items.map(\.number) == [7, 3])
        #expect(page.items[0].status == .pending)
        #expect(page.items[1].subject == nil)
        #expect(page.items[0].lastActivityAt == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(page.nextCursor == "c2")
    }

    @Test func threadWithEveryBodyKind() throws {
        let thread = try decode(TicketThread.self, Fixture.thread(7))
        #expect(thread.ticket.number == 7)
        #expect(thread.messages.map(\.body) == [.text("Hi"), .html(document: "<p>Hi</p>"), .empty])
        #expect(thread.messages[0].author == .customer)
        #expect(thread.messages[1].attachments == [AttachmentInfo(id: "att_1", filename: "invoice.pdf", contentType: "application/pdf", size: 1024)])
    }

    @Test func unknownBodyKindFails() {
        #expect(throws: DecodingError.self) {
            try decode(MessageBody.self, #"{"kind":"video"}"#)
        }
    }

    @Test func unreadWithAndWithoutHasTickets() throws {
        #expect(try decode(UnreadAnswer.self, Fixture.unread).hasTickets)
        #expect(try decode(UnreadAnswer.self, Fixture.unreadNone).hasTickets == false)
        let older = try decode(UnreadAnswer.self, #"{"count":1}"#)
        #expect(older.count == 1 && older.hasTickets)
    }

    @Test func sessionAvailabilityAttachmentTicket() throws {
        let session = try decode(SessionAnswer.self, Fixture.session)
        #expect(session.sessionToken == Token.session)
        #expect(session.expiresAt == Date(timeIntervalSince1970: 4_102_444_800))
        let away = try decode(Availability.self, Fixture.availabilityAway)
        #expect(away.nextOpening == Availability.NextOpening(day: 1, time: "09:00", timezone: "Europe/Bucharest"))
        #expect(try decode(Availability.self, Fixture.availabilityLive).live)
        #expect(try decode(AttachmentInfo.self, Fixture.attachment).id == "att_9")
        #expect(try decode(ChatSocketTicket.self, Fixture.socketTicket).ticket.hasPrefix("tenant.product."))
    }

    @Test func agentsOnlineUpdatesLive() throws {
        let within = Availability(live: false, agentsOnline: false, withinOfficeHours: true, nextOpening: nil)
        #expect(within.withAgentsOnline(true).live)
        let outside = Availability(live: false, agentsOnline: false, withinOfficeHours: false, nextOpening: nil)
        #expect(outside.withAgentsOnline(true).live == false)
    }
}

@Suite("Error mapping")
struct ErrorMappingTests {
    private func map(_ response: FakeResponse) -> MotenyaError {
        let url = URL(staticString: "https://x.test")
        let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: nil, headerFields: response.headers)
        return ResponseMapping.error(status: response.status, data: Data(response.body.utf8), headers: http ?? HTTPURLResponse())
    }

    @Test func statuses() {
        #expect(map(.error(404, "unavailable")) == .unavailable)
        #expect(map(.error(404, "not-found")) == .notFound)
        #expect(map(.error(403, "forbidden")) == .forbidden)
        #expect(map(.error(429, "rate-limited", headers: ["Retry-After": "60"])) == .rateLimited(retryAfter: 60))
        #expect(map(.error(429, "rate-limited")) == .rateLimited(retryAfter: nil))
        #expect(map(.error(413, "invalid", code: "FILE_TOO_LARGE", field: "file")) == .fileTooLarge)
        #expect(map(FakeResponse(status: 500, body: "oops")) == .unexpectedResponse(status: 500))
    }

    @Test func invalidCodes() {
        #expect(map(.error(400, "invalid", code: "EMAIL_INVALID", field: "email")) == .invalidInput(code: "EMAIL_INVALID", field: "email"))
        #expect(map(.error(400, "invalid")) == .invalidInput(code: "INPUT_INVALID", field: nil))
        #expect(map(.error(400, "invalid", code: "SIGNATURE_INVALID")) == .signatureInvalid)
        #expect(map(.error(400, "invalid", code: "SIGNATURE_EXPIRED")) == .signatureExpired)
        #expect(map(.error(400, "invalid", code: "IDENTITY_MISSING")) == .identityMissing)
        #expect(map(.error(400, "invalid", code: "IDENTITY_MISMATCH")) == .identityMismatch)
    }
}
