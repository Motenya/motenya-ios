#if canImport(UIKit)
import SwiftUI

struct ChatScreen: View {
    @StateObject private var model: ChatViewModel

    init(context: SupportContext) {
        _model = StateObject(wrappedValue: ChatViewModel(context: context))
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        VStack(spacing: 0) {
            AvailabilityBanner(availability: model.availability, strings: strings)
            content.frame(maxHeight: .infinity)
        }
        .navigationTitle(strings.text("chat.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.run() }
        .showsTicket(model.openThread?.ticket.number)
    }

    @ViewBuilder
    private var content: some View {
        switch model.conversation {
        case .new:
            VStack {
                Spacer()
                Text(strings.text(model.introKey))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                Spacer()
            }
            .safeAreaInset(edge: .bottom) { composer }
        case .loading:
            ProgressView()
        case .failed:
            VStack(spacing: 12) {
                Text(strings.text("chat.failed")).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(strings.text("chat.new")) { Task { await model.startNewConversation() } }
            }
            .padding()
        case .open(_, let thread):
            MessageList(messages: thread.messages, context: model.context, download: download) {
                if model.isAway, model.showsEmailPrompt { EmailPromptView(model: model) }
            } footer: {
                if model.teamTyping {
                    Text(strings.typing(model.context.kbName))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !model.isAway, model.showsEmailPrompt { EmailPromptView(model: model) }
                PushPromptCard(model: model.pushPrompt, strings: strings)
            }
            .safeAreaInset(edge: .bottom) {
                if model.isConversationClosed {
                    Button(strings.text("chat.new")) { Task { await model.startNewConversation() } }
                        .buttonStyle(.borderedProminent)
                        .padding()
                } else {
                    composer
                }
            }
        }
    }

    private var composer: some View {
        Composer(
            text: $model.composerText,
            attachments: model.attachments,
            placeholder: strings.text("chat.placeholder"),
            sendLabel: strings.text("request.send"),
            canSend: model.canSend,
            isSending: model.isSending,
            problem: model.problem,
            strings: strings
        ) { Task { await model.send() } }
    }

    private func download(_ attachment: AttachmentInfo) async -> URL? {
        let context = model.context
        guard let data = try? await context.api.download(attachmentId: attachment.id) else { return nil }
        return try? context.runtime.files.save(data, attachmentId: attachment.id, filename: attachment.filename ?? strings.text("files.unnamed"))
    }
}

/// "We're online", or "We're away" and when chat is back.
private struct AvailabilityBanner: View {
    let availability: Availability?
    let strings: Strings

    var body: some View {
        if let availability {
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(availability.live ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(strings.text(availability.live ? "chat.online" : "chat.away"))
                    if !availability.live, let next = availability.nextOpening {
                        Text(backAt(next)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .font(.footnote)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func backAt(_ next: Availability.NextOpening) -> String {
        let zone = next.timezone == TimeZone.current.identifier ? nil : next.timezone
        return strings.backAt(weekday: strings.weekday(next.day), time: next.time, timezone: zone)
    }
}

/// "Get replies by email", inline and dismissible.
private struct EmailPromptView: View {
    @ObservedObject var model: ChatViewModel

    private var strings: Strings { model.context.strings }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.email == .saved {
                HStack {
                    Text(strings.text("chat.emailSaved"))
                    Spacer()
                    Button { model.dismissEmailPrompt() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(strings.text("close"))
                }
            } else {
                Text(strings.text("chat.emailTitle")).font(.subheadline.weight(.semibold))
                Text(strings.text(model.isAway ? "chat.emailAway" : "chat.emailLive")).foregroundStyle(.secondary)
                TextField(strings.text("request.email"), text: $model.emailDraft)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                if let problem = model.emailProblem {
                    Text(problem).foregroundStyle(.red)
                }
                HStack {
                    Button(strings.text(model.isSavingEmail ? "request.sending" : "chat.save")) {
                        Task { await model.saveEmail() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isSavingEmail)
                    Button(strings.text("chat.notNow")) { model.dismissEmailPrompt() }
                        .buttonStyle(.bordered)
                }
            }
        }
        .font(.footnote)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(uiColor: .secondarySystemBackground)))
    }
}
#endif
