import Foundation

/// The chat (chat mode; mirrors motenya-widget `src/ui/chat.ts` and `ChatPanel.tsx`). The first
/// message starts the chat (`POST chats`); then the socket pushes team messages and typing, and the
/// conversation is polled whenever the socket is not live. The last chat's number is remembered so
/// reopening shows it.
@MainActor
final class ChatViewModel: ObservableObject {
    static let pollInterval: Duration = .seconds(30)

    enum Conversation: Equatable {
        /// No chat yet: the composer sends the first message.
        case new
        case loading(number: Int)
        case failed(number: Int)
        case open(number: Int, thread: TicketThread)
    }

    /// "Get replies by email": `unknown` asks (inline, dismissible), `saved` thanks, the others show nothing.
    enum EmailPrompt: Equatable {
        case unknown, saved, known, dismissed
    }

    let context: SupportContext
    let attachments: AttachmentsModel
    let pushPrompt: PushPromptModel
    @Published private(set) var availability: Availability?
    @Published private(set) var conversation: Conversation = .new
    @Published private(set) var link: ChatConnection.Link = .off
    @Published private(set) var teamTyping = false
    @Published private(set) var isSending = false
    @Published private(set) var problem: String?
    @Published private(set) var email: EmailPrompt = .unknown
    @Published private(set) var isSavingEmail = false
    @Published private(set) var emailProblem: String?
    @Published var emailDraft = ""
    @Published var composerText = "" {
        didSet { if composerText != oldValue, !composerText.isEmpty { typed() } }
    }

    private var isIdentified = false
    private var connection: ChatConnection?
    private var connectionEvents: Task<Void, Never>?
    private var typing = TypingThrottle()
    private var typingIdle: Task<Void, Never>?
    private let uptime: () -> TimeInterval

    init(context: SupportContext, uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.context = context
        self.uptime = uptime
        let api = context.api
        attachments = AttachmentsModel(upload: { try await api.upload($0) })
        pushPrompt = PushPromptModel(context: context)
    }

    var isAway: Bool { availability.map { !$0.live } ?? false }

    var openThread: TicketThread? {
        if case .open(_, let thread) = conversation { return thread }
        return nil
    }

    /// A solved or closed chat takes no more messages: offer a new conversation instead.
    var isConversationClosed: Bool { openThread.map { !$0.ticket.status.acceptsActions } ?? false }

    /// Replies to this app's conversations go by email too (the tenant's per-app setting).
    var emailsReplies: Bool { context.config.emailsReplies }

    var showsEmailPrompt: Bool {
        emailsReplies && !isIdentified && openThread != nil && (email == .unknown || email == .saved)
    }

    /// The away intro promises email only when replies are emailed.
    var introKey: String {
        guard isAway else { return "chat.intro" }
        return emailsReplies ? "chat.introAway" : "chat.introAwayHere"
    }

    var canSend: Bool {
        let hasText = !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch conversation {
        case .new: return !isSending && attachments.canSend && hasText
        case .open: return !isSending && attachments.canSend && (hasText || !attachments.readyIds.isEmpty)
        case .loading, .failed: return false
        }
    }

    // MARK: Lifecycle

    /// The view's `.task`: loads, then polls while the socket is not live, until cancelled.
    func run() async {
        await start()
        while !Task.isCancelled {
            do {
                try await context.runtime.sleeper.sleep(for: Self.pollInterval)
            } catch {
                break
            }
            if link != .live { await refresh() }
        }
        disconnect()
    }

    func start() async {
        let credentials = context.api.credentials
        isIdentified = await credentials.isIdentified()
        let memory = await credentials.chatMemory()
        email = isIdentified || memory.emailKnown ? .known : .unknown
        async let availability = try? context.api.availability()
        if let number = memory.number {
            conversation = .loading(number: number)
            await open(number)
        }
        self.availability = await availability
    }

    // MARK: Sending

    func send() async {
        guard canSend else { return }
        switch conversation {
        case .new: await startChat()
        case .open(let number, _): await reply(to: number)
        case .loading, .failed: return
        }
    }

    private func startChat() async {
        isSending = true
        problem = nil
        defer { isSending = false }
        let input = ChatInput(message: composerText, language: context.language, attachmentIds: attachments.readyIds)
        do {
            let number = try await context.api.startChat(input)
            composerText = ""
            attachments.clear()
            conversation = .loading(number: number)
            await open(number)
            await pushPrompt.firstSendSucceeded()
        } catch {
            problem = context.strings.formProblem(MotenyaError.wrapping(error))
        }
    }

    private func reply(to number: Int) async {
        stopTyping()
        isSending = true
        problem = nil
        defer { isSending = false }
        do {
            try await context.api.reply(to: number, text: composerText, attachmentIds: attachments.readyIds)
            composerText = ""
            attachments.clear()
            await refresh()
        } catch {
            problem = context.strings.actionProblem(MotenyaError.wrapping(error))
        }
    }

    /// "New conversation": the last chat is no longer the one to reopen.
    func startNewConversation() async {
        disconnect()
        await context.api.credentials.rememberChat(number: nil)
        conversation = .new
        teamTyping = false
        problem = nil
    }

    // MARK: Email

    func saveEmail() async {
        let address = emailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email == .unknown, !isSavingEmail else { return }
        guard address.contains("@") else {
            emailProblem = context.strings.fieldProblem(field: "email", code: "EMAIL_INVALID")
            return
        }
        isSavingEmail = true
        emailProblem = nil
        defer { isSavingEmail = false }
        do {
            switch try await context.api.setChatEmail(address) {
            case .saved: email = .saved
            case .alreadyKnown: email = .known
            }
        } catch {
            emailProblem = context.strings.emailProblem(MotenyaError.wrapping(error))
        }
    }

    func dismissEmailPrompt() {
        if email == .unknown || email == .saved { email = .dismissed }
    }

    // MARK: Conversation

    private func open(_ number: Int) async {
        do {
            let thread = try await context.api.thread(number)
            guard conversation == .loading(number: number) else { return }
            conversation = .open(number: number, thread: thread)
            connect(number)
            await context.runtime.badge.refresh()
        } catch MotenyaError.notFound {
            // Gone (another contact's, or deleted): start afresh rather than keep reopening it.
            await context.api.credentials.rememberChat(number: nil)
            conversation = .new
        } catch MotenyaError.credentialsLost {
            conversation = .new
            email = .unknown
        } catch {
            conversation = .failed(number: number)
        }
    }

    func refresh() async {
        guard case .open(let number, _) = conversation else { return }
        guard let fresh = try? await context.api.thread(number) else { return }
        guard case .open(number, let current) = conversation else { return }
        var merged = fresh
        merged.messages = Self.keepingPushed(fresh.messages, current: current.messages)
        conversation = .open(number: number, thread: merged)
    }

    /// A fetched copy of the thread keeps messages pushed since the fetch began: those it does not
    /// have yet and that are no older than its newest one.
    static func keepingPushed(_ fresh: [ThreadMessage], current: [ThreadMessage]) -> [ThreadMessage] {
        let known = Set(fresh.map(\.id))
        let newest = fresh.map(\.createdAt).max() ?? .distantPast
        let pushed = current.filter { !known.contains($0.id) && $0.createdAt >= newest }
        return fresh + pushed
    }

    // MARK: Socket

    private func connect(_ number: Int) {
        disconnect()
        let connection = context.runtime.makeChatConnection()
        self.connection = connection
        connectionEvents = Task { [weak self] in
            await connection.start()
            for await event in connection.events {
                guard let self else { return }
                await self.handle(event, for: number)
            }
        }
    }

    private func disconnect() {
        typingIdle?.cancel()
        typingIdle = nil
        typing = TypingThrottle()
        connectionEvents?.cancel()
        connectionEvents = nil
        if let connection { Task { await connection.stop() } }
        connection = nil
        link = .off
        teamTyping = false
    }

    private func handle(_ event: ChatConnection.Event, for number: Int) async {
        switch event {
        case .link(let link):
            self.link = link
        case .credentialsLost:
            disconnect()
            conversation = .new
            email = .unknown
        case .message(.hello(let online)):
            availability = availability?.withAgentsOnline(online)
            await refresh()
        case .message(.agents(let online)):
            availability = availability?.withAgentsOnline(online)
        case .message(.typing(let ticket, let isTyping)):
            if ticket == number { teamTyping = isTyping }
        case .message(.message(let ticket, let message)):
            guard ticket == number, case .open(number, var thread) = conversation else { return }
            guard !thread.messages.contains(where: { $0.id == message.id }) else { return }
            thread.messages.append(message)
            conversation = .open(number: number, thread: thread)
            if message.author == .team {
                teamTyping = false
                await refresh()
            }
        }
    }

    // MARK: Typing

    private func typed() {
        guard case .open(let number, _) = conversation, let connection else { return }
        if typing.keystroke(at: uptime()) {
            Task { await connection.send(ChatTypingFrame(ticketNumber: number, typing: true)) }
        }
        typingIdle?.cancel()
        let sleeper = context.runtime.sleeper
        typingIdle = Task { [weak self] in
            do {
                try await sleeper.sleep(for: TypingThrottle.idleTimeout)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.stopTyping()
        }
    }

    private func stopTyping() {
        typingIdle?.cancel()
        typingIdle = nil
        guard typing.stop(), case .open(let number, _) = conversation, let connection else { return }
        Task { await connection.send(ChatTypingFrame(ticketNumber: number, typing: false)) }
    }
}
