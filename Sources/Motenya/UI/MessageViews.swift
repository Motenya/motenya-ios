#if canImport(UIKit)
import SwiftUI

/// One thread message: team messages under the KB's name, the user's own on the trailing side.
struct MessageRow: View {
    let message: ThreadMessage
    let context: SupportContext
    let download: (AttachmentInfo) async -> URL?

    private var isOwn: Bool { message.author == .customer }

    var body: some View {
        HStack {
            if isOwn { Spacer(minLength: 40) }
            VStack(alignment: isOwn ? .trailing : .leading, spacing: 4) {
                Text("\(isOwn ? context.strings.text("thread.you") : context.kbName) · \(message.createdAt.formatted(.dateTime.day().month().hour().minute().locale(context.locale)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    messageBody
                    MessageAttachments(attachments: message.attachments, strings: context.strings, download: download)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(isOwn ? Color.accentColor.opacity(0.15) : Color(uiColor: .secondarySystemBackground))
                )
            }
            if !isOwn { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder
    private var messageBody: some View {
        switch message.body {
        case .text(let text):
            Text(text).textSelection(.enabled)
        case .html(let document):
            HTMLMessageView(document: document)
                .accessibilityLabel(context.strings.text("thread.emailMessage"))
        case .empty:
            EmptyView()
        }
    }
}

/// A message list scrolled to the newest.
struct MessageList<Header: View, Footer: View>: View {
    let messages: [ThreadMessage]
    let context: SupportContext
    let download: (AttachmentInfo) async -> URL?
    @ViewBuilder let header: () -> Header
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    header()
                    ForEach(messages) { message in
                        MessageRow(message: message, context: context, download: download)
                    }
                    footer()
                    Color.clear.frame(height: 1).id(Self.bottom)
                }
                .padding()
            }
            .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            .onChange(of: messages.count) { _ in
                withAnimation { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
        }
    }

    private static var bottom: String { "motenya.bottom" }
}

/// Text field, attach button and send button.
struct Composer: View {
    @Binding var text: String
    @ObservedObject var attachments: AttachmentsModel
    let placeholder: String
    let sendLabel: String
    let canSend: Bool
    let isSending: Bool
    let problem: String?
    let strings: Strings
    let send: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.red)
            }
            PickedFilesList(model: attachments, strings: strings)
            HStack(alignment: .bottom, spacing: 10) {
                AttachButton(model: attachments, strings: strings)
                    .padding(.bottom, 8)
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.roundedBorder)
                Button(action: send) {
                    if isSending { ProgressView() } else { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                }
                .disabled(!canSend)
                .accessibilityLabel(sendLabel)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
#endif
