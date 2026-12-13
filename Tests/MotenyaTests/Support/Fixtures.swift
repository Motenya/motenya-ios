import Foundation

/// Answers as the widget API sends them.
enum Fixture {
    static func config(
        mode: String = "tickets",
        markSolved: Bool? = nil,
        names: String = #"[{"language":"en","name":"Acme Help"},{"language":"ro","name":"Ajutor Acme"}]"#,
        app: String = appSettings(push: false, emailReplies: true)
    ) -> String {
        let solved = markSolved.map { #","markSolved":\#($0)"# } ?? ""
        return #"{"kb":{"defaultLanguage":"en","names":\#(names)},"supportUrl":"https://help.acme.test/support","mode":"\#(mode)","officeHours":null,"app":\#(app)\#(solved)}"#
    }

    static func appSettings(push: Bool, emailReplies: Bool) -> String {
        #"{"push":\#(push),"emailReplies":\#(emailReplies)}"#
    }

    static let search = #"{"hits":[{"articleId":"A1","title":"Reset your password","url":"https://help.acme.test/a/reset","snippet":[{"text":"How to ","highlighted":false},{"text":"reset","highlighted":true}]},{"title":"Bad","url":"javascript:alert(1)","snippet":[]}]}"#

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

    /// Every block type, nested lists and quotes, plus what a newer API might add: an unknown block,
    /// inline, mark, link kind and field, and a known block that cannot be read (an image without URL).
    static let article = #"""
    {"id":"A1","title":"Reset your password","language":"en","url":"https://help.acme.test/en/reset","updatedAt":"2026-12-01T10:00:00.000Z","extra":{"x":1},
     "body":{"version":1,"blocks":[
      {"type":"heading","level":2,"inlines":[{"type":"text","text":"Set ","marks":[]},{"type":"text","text":"up","marks":["bold"]}]},
      {"type":"paragraph","inlines":[
        {"type":"text","text":"One ","marks":[]},{"type":"text","text":"two","marks":["italic","sparkle"]},
        {"type":"text","text":"three","marks":["strike"]},{"type":"text","text":"four","marks":["code"]},{"type":"break"},
        {"type":"emoji","name":"wave"},
        {"type":"link","target":{"kind":"article","articleId":"A2","url":"https://help.acme.test/en/other"},"inlines":[{"type":"text","text":"other","marks":[]}]},
        {"type":"link","target":{"kind":"file","url":"https://media.motenya.app/01HZ/Price%20list.pdf","name":"Price list.pdf"},"inlines":[{"type":"text","text":"pdf","marks":[]}]},
        {"type":"link","target":{"kind":"web","url":"mailto:a@acme.test"},"inlines":[{"type":"text","text":"mail","marks":[]}]},
        {"type":"link","target":{"kind":"hologram","url":"https://x.test"},"inlines":[{"type":"text","text":"later","marks":[]}]}
      ]},
      {"type":"list","ordered":true,"start":3,"items":[
        {"checked":null,"blocks":[{"type":"paragraph","inlines":[{"type":"text","text":"first","marks":[]}]},
          {"type":"list","ordered":false,"start":null,"items":[{"checked":null,"blocks":[{"type":"paragraph","inlines":[{"type":"text","text":"nested","marks":[]}]}]}]}]}
      ]},
      {"type":"list","ordered":false,"start":null,"items":[
        {"checked":true,"blocks":[{"type":"paragraph","inlines":[{"type":"text","text":"done","marks":[]}]}]},
        {"checked":false,"blocks":[{"type":"paragraph","inlines":[{"type":"text","text":"todo","marks":[]}]}]}
      ]},
      {"type":"quote","blocks":[{"type":"paragraph","inlines":[{"type":"text","text":"quoted","marks":[]}]},{"type":"carousel"}]},
      {"type":"code","language":"js","text":"let a = 1"},
      {"type":"code","language":null,"text":"plain"},
      {"type":"table","align":["left","right",null,"justify"],"header":[[{"type":"text","text":"A","marks":[]}],[{"type":"text","text":"B","marks":[]}]],"rows":[[[{"type":"text","text":"a","marks":[]}],[{"type":"text","text":"b","marks":[]}]]]},
      {"type":"image","url":"https://media.motenya.app/a.png","alt":"Shot","title":"Title"},
      {"type":"image","alt":"No URL"},
      {"type":"video","provider":"youtube","videoId":"dQw4w9WgXcQ","url":"https://www.youtube.com/watch?v=dQw4w9WgXcQ","thumbnailUrl":"https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg","title":null},
      {"type":"carousel","slides":[]},
      {"type":"divider"}
     ]}}
    """#
}
