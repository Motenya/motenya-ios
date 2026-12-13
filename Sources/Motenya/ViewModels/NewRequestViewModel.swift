import Foundation

/// The request form (tickets mode). An anonymous user without a visitor token also gives an email
/// and a name; the API's answer then carries the visitor token that identifies them from now on.
/// A successful send hands back the new thread as far as it is known, for the thread screen to show
/// at once.
@MainActor
final class NewRequestViewModel: ObservableObject {
    static let subjectMax = 200
    static let messageMax = 50_000
    static let nameMax = 100

    enum State: Equatable {
        case editing(problem: String?)
        /// Also after a successful send, until the thread replaces the form.
        case sending
    }

    let context: SupportContext
    let attachments: AttachmentsModel
    @Published var email = ""
    @Published var name = ""
    @Published var subject = ""
    @Published var message = ""
    @Published private(set) var needsContact = false
    @Published private(set) var state: State = .editing(problem: nil)

    init(context: SupportContext) {
        self.context = context
        let api = context.api
        attachments = AttachmentsModel(upload: { try await api.upload($0) })
    }

    func load() async {
        needsContact = await context.api.credentials.credential() == nil
    }

    var canSend: Bool {
        state != .sending && attachments.canSend
    }

    /// The new thread, seeded with what was sent; nil when it did not go through.
    @discardableResult
    func send() async -> TicketThread? {
        guard canSend else { return nil }
        if let problem = localProblem() {
            state = .editing(problem: problem)
            return nil
        }
        state = .sending
        let input = NewTicketInput(
            contact: needsContact ? ContactInput(email: trimmed(email), name: trimmed(name)) : nil,
            subject: trimmed(subject),
            message: message,
            language: context.language,
            attachmentIds: attachments.readyIds
        )
        do {
            let number = try await context.api.createTicket(input)
            let thread = Self.seed(number: number, input: input, attachments: attachments.readyAttachments)
            attachments.clear()
            return thread
        } catch {
            let error = MotenyaError.wrapping(error)
            if error == .credentialsLost { needsContact = true }
            state = .editing(problem: context.strings.formProblem(error))
            return nil
        }
    }

    /// The thread as the API will show it: the subject and the message just sent, with its files.
    private static func seed(number: Int, input: NewTicketInput, attachments: [AttachmentInfo]) -> TicketThread {
        let now = Date()
        let message = ThreadMessage(id: "sent-\(number)", author: .customer, createdAt: now, body: .text(input.message), attachments: attachments)
        let ticket = TicketSummary(number: number, subject: input.subject, status: .open, lastActivityAt: now)
        return TicketThread(ticket: ticket, messages: [message])
    }

    /// The limits the API checks too, so the user hears about them before a round trip.
    private func localProblem() -> String? {
        let strings = context.strings
        if needsContact {
            let email = trimmed(email)
            if email.isEmpty || !email.contains("@") { return strings.fieldProblem(field: "email", code: "EMAIL_INVALID") }
            let name = trimmed(name)
            if name.isEmpty || name.count > Self.nameMax { return strings.fieldProblem(field: "name", code: "NAME_INVALID") }
        }
        let subject = trimmed(subject)
        if subject.isEmpty { return strings.fieldProblem(field: "subject", code: "SUBJECT_EMPTY") }
        if subject.count > Self.subjectMax { return strings.fieldProblem(field: "subject", code: "SUBJECT_TOO_LONG") }
        if trimmed(message).isEmpty { return strings.fieldProblem(field: "message", code: "BODY_EMPTY") }
        if message.count > Self.messageMax { return strings.fieldProblem(field: "message", code: "BODY_TOO_LONG") }
        return nil
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
