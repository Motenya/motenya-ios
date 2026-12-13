#if canImport(UIKit)
import SwiftUI

struct ThreadScreen: View {
    @StateObject private var model: ThreadViewModel
    @Themed private var theme: SupportTheme

    init(model: @autoclosure @escaping () -> ThreadViewModel) {
        _model = StateObject(wrappedValue: model())
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .supportScreen(theme)
            .navigationTitle(strings.requestNumber(model.number))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if case .loaded(let thread) = model.state {
                    ToolbarItem(placement: .principal) { title(thread.ticket) }
                }
                if model.canMarkResolved {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button(strings.text("thread.markResolved")) { Task { await model.markResolved() } }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel(strings.text("more"))
                    }
                }
            }
            .showsTicket(model.number)
            .task {
                await model.start()
                await model.keepFresh()
            }
    }

    /// The subject (else the number) over the status.
    private func title(_ ticket: TicketSummary) -> some View {
        VStack(spacing: 2) {
            Text(ticket.subject ?? strings.requestNumber(ticket.number))
                .font(theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(theme.text)
                .lineLimit(1)
            StatusChip(status: ticket.status, strings: strings)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Where the answer to a request just sent will come.
    private var replyNote: String? {
        guard model.isJustCreated else { return nil }
        return strings.text(model.context.config.emailsReplies ? "thread.replyNote" : "thread.replyNoteHere")
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
        case .notFound:
            HintText(text: strings.text("request.notFound")).padding()
        case .failed:
            VStack(spacing: 12) {
                HintText(text: strings.text("requests.failed")).multilineTextAlignment(.center)
                Button(strings.text("retry")) { Task { await model.load() } }.foregroundStyle(theme.accentText)
            }
            .padding()
        case .loaded(let thread):
            MessageList(messages: thread.messages, context: model.context, download: model.download, firstMessageNote: replyNote) {
                PushPromptCard(model: model.pushPrompt, strings: strings)
            } footer: {
                EmptyView()
            }
            .refreshable { await model.load() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Composer(
                    text: $model.replyText,
                    attachments: model.attachments,
                    placeholder: strings.text("reply.placeholder"),
                    sendLabel: strings.text("reply.send"),
                    canSend: model.canSendReply,
                    isSending: model.isSending,
                    problem: model.problem ?? (model.downloadFailed ? strings.text("files.downloadFailed") : nil),
                    strings: strings
                ) { Task { await model.sendReply() } }
            }
        }
    }
}
#endif
