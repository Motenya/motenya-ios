import Foundation

/// One request's thread: messages oldest first, the reply composer and "Mark as resolved". Refreshed
/// every 30 s while on screen (`keepFresh()`), which also marks new team replies read.
@MainActor
final class ThreadViewModel: ObservableObject {
    static let refreshInterval: Duration = .seconds(30)

    enum State: Equatable {
        case loading
        case loaded(TicketThread)
        case notFound
        case failed
    }

    let context: SupportContext
    let number: Int
    let attachments: AttachmentsModel
    @Published private(set) var state: State = .loading
    @Published var replyText = ""
    @Published private(set) var isSending = false
    @Published private(set) var problem: String?
    @Published private(set) var downloadFailed = false

    init(context: SupportContext, number: Int) {
        self.context = context
        self.number = number
        let api = context.api
        attachments = AttachmentsModel(upload: { try await api.upload($0) })
    }

    var thread: TicketThread? {
        if case .loaded(let thread) = state { return thread }
        return nil
    }

    var canMarkResolved: Bool { context.config.marksResolved && thread?.ticket.status.acceptsActions == true && !isSending }

    var canSendReply: Bool {
        let hasText = !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return !isSending && attachments.canSend && (hasText || !attachments.readyIds.isEmpty)
    }

    func load() async {
        do {
            state = .loaded(try await context.api.thread(number))
            // Opening the thread marked its replies read.
            await context.runtime.badge.refresh()
        } catch MotenyaError.notFound {
            state = .notFound
        } catch {
            // Keep showing what was loaded; only a first load fails visibly.
            if thread == nil { state = .failed }
        }
    }

    /// Runs until cancelled (the view's `.task`).
    func keepFresh() async {
        while !Task.isCancelled {
            do {
                try await context.runtime.sleeper.sleep(for: Self.refreshInterval)
            } catch {
                return
            }
            await load()
        }
    }

    func sendReply() async {
        guard canSendReply else { return }
        isSending = true
        problem = nil
        defer { isSending = false }
        do {
            try await context.api.reply(to: number, text: replyText, attachmentIds: attachments.readyIds)
            replyText = ""
            attachments.clear()
            await load()
        } catch {
            problem = context.strings.actionProblem(MotenyaError.wrapping(error))
        }
    }

    func markResolved() async {
        guard canMarkResolved else { return }
        isSending = true
        problem = nil
        defer { isSending = false }
        do {
            try await context.api.markResolved(number)
            await load()
        } catch {
            problem = context.strings.actionProblem(MotenyaError.wrapping(error))
        }
    }

    /// The attachment as a local file to share or open; nil when it could not be downloaded.
    func download(_ attachment: AttachmentInfo) async -> URL? {
        downloadFailed = false
        do {
            let data = try await context.api.download(attachmentId: attachment.id)
            let name = attachment.filename ?? context.strings.text("files.unnamed")
            return try context.runtime.files.save(data, attachmentId: attachment.id, filename: name)
        } catch {
            downloadFailed = true
            return nil
        }
    }
}
