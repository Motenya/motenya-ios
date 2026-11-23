import Foundation

/// Answers as the widget API sends them.
enum Fixture {
    static func config(
        mode: String = "tickets",
        accent: String? = "#0055ff",
        names: String = #"[{"language":"en","name":"Acme Help"},{"language":"ro","name":"Ajutor Acme"}]"#,
        app: String = appSettings(push: false, emailReplies: true)
    ) -> String {
        let accent = accent.map { "\"\($0)\"" } ?? "null"
        return #"{"kb":{"defaultLanguage":"en","names":\#(names)},"look":{"accent":\#(accent),"position":"bottom-right"},"supportUrl":"https://help.acme.test/support","mode":"\#(mode)","officeHours":null,"app":\#(app)}"#
    }

    static func appSettings(push: Bool, emailReplies: Bool) -> String {
        #"{"push":\#(push),"emailReplies":\#(emailReplies)}"#
    }

    static let search = #"{"hits":[{"title":"Reset your password","url":"https://help.acme.test/a/reset","snippet":[{"text":"How to ","highlighted":false},{"text":"reset","highlighted":true}]},{"title":"Bad","url":"javascript:alert(1)","snippet":[]}]}"#

    static func created(_ number: Int, visitorToken: String?) -> String {
        let token = visitorToken.map { "\"\($0)\"" } ?? "null"
        return #"{"number":\#(number),"visitorToken":\#(token)}"#
    }

    static let ticketPage = #"{"items":[{"number":7,"subject":"Order","status":"pending","lastActivityAt":1700000000000},{"number":3,"subject":null,"status":"solved","lastActivityAt":1690000000000}],"nextCursor":"c2"}"#

    static func ticketSummary(_ number: Int, status: String = "open") -> String {
        #"{"number":\#(number),"subject":"Help","status":"\#(status)","lastActivityAt":1700000000000}"#
    }

    static func message(id: String, author: String = "team", at: Int = 1700000000000, text: String = "Hello") -> String {
        #"{"id":"\#(id)","author":"\#(author)","createdAt":\#(at),"body":{"kind":"text","text":"\#(text)"},"attachments":[]}"#
    }

    static func thread(_ number: Int, status: String = "open", messages: [String]? = nil) -> String {
        let messages = messages ?? [
            message(id: "m1", author: "customer", at: 1700000000000, text: "Hi"),
            #"{"id":"m2","author":"team","createdAt":1700000001000,"body":{"kind":"html","document":"<p>Hi</p>"},"attachments":[{"id":"att_1","filename":"invoice.pdf","contentType":"application/pdf","size":1024}]}"#,
            #"{"id":"m3","author":"team","createdAt":1700000002000,"body":{"kind":"empty"},"attachments":[]}"#,
        ]
        return #"{"ticket":\#(ticketSummary(number, status: status)),"messages":[\#(messages.joined(separator: ","))]}"#
    }

    static let unread = #"{"count":2,"hasTickets":true}"#
    static let unreadNone = #"{"count":0,"hasTickets":false}"#
    static let session = #"{"sessionToken":"\#(Token.session)","expiresAt":4102444800000}"#
    static let renewedSession = #"{"sessionToken":"\#(Token.renewed)","expiresAt":4102444800000}"#
    static let availabilityLive = #"{"live":true,"agentsOnline":true,"withinOfficeHours":true,"nextOpening":null}"#
    static let availabilityAway = #"{"live":false,"agentsOnline":false,"withinOfficeHours":false,"nextOpening":{"day":1,"time":"09:00","timezone":"Europe/Bucharest"}}"#
    static let attachment = #"{"id":"att_9","filename":"photo.jpg","contentType":"image/jpeg","size":3}"#
    static let socketTicket = #"{"ticket":"tenant.product.\#(String(repeating: "n", count: 43))"}"#
}
