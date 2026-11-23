#if canImport(UIKit)
import SwiftUI

struct ThreadScreen: View {
    @StateObject private var model: ThreadViewModel

    init(context: SupportContext, number: Int) {
        _model = StateObject(wrappedValue: ThreadViewModel(context: context, number: number))
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        content
            .navigationTitle(strings.requestNumber(model.number))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.canMarkResolved {
                    ToolbarItem(placement: .primaryAction) {
                        Button(strings.text("thread.markResolved")) { Task { await model.markResolved() } }
                    }
                }
            }
            .showsTicket(model.number)
            .task {
                await model.load()
                await model.keepFresh()
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
        case .notFound:
            Text(strings.text("request.notFound")).foregroundStyle(.secondary).padding()
        case .failed:
            VStack(spacing: 12) {
                Text(strings.text("requests.failed")).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(strings.text("retry")) { Task { await model.load() } }
            }
            .padding()
        case .loaded(let thread):
            MessageList(messages: thread.messages, context: model.context, download: model.download) {
                header(thread.ticket)
            } footer: {
                EmptyView()
            }
            .refreshable { await model.load() }
            .safeAreaInset(edge: .bottom) {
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

    private func header(_ ticket: TicketSummary) -> some View {
        VStack(spacing: 2) {
            if let subject = ticket.subject {
                Text(subject).font(.footnote.weight(.semibold))
            }
            Text(strings.status(ticket.status)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
#endif
