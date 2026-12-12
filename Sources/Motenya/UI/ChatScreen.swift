#if canImport(UIKit)
import SwiftUI

struct ChatScreen: View {
    @StateObject private var model: ChatViewModel
    @Themed private var theme: SupportTheme

    init(context: SupportContext) {
        _model = StateObject(wrappedValue: ChatViewModel(context: context))
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        VStack(spacing: 0) {
            AvailabilityBanner(availability: model.availability, strings: strings)
            content.frame(maxHeight: .infinity)
        }
        .supportScreen(theme)
        .brandedTitle(model.context.kbName, theme: theme)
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
                    .font(theme.font(.subheadline))
                    .foregroundStyle(theme.textMuted)
                    .multilineTextAlignment(.center)
                    .padding()
                Spacer()
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        case .loading:
            ProgressView()
        case .failed:
            VStack(spacing: 12) {
                HintText(text: strings.text("chat.failed")).multilineTextAlignment(.center)
                Button(strings.text("chat.new")) { Task { await model.startNewConversation() } }
                    .buttonStyle(PrimaryButtonStyle(theme: theme))
            }
            .padding()
        case .open(_, let thread):
            MessageList(messages: thread.messages, context: model.context, download: download) {
                if model.isAway, model.showsEmailPrompt { EmailPromptView(model: model) }
            } footer: {
                if model.teamTyping {
                    HintText(text: strings.typing(model.context.kbName))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !model.isAway, model.showsEmailPrompt { EmailPromptView(model: model) }
                PushPromptCard(model: model.pushPrompt, strings: strings)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.isConversationClosed {
                    Button(strings.text("chat.new")) { Task { await model.startNewConversation() } }
                        .buttonStyle(PrimaryButtonStyle(theme: theme))
                        .padding(Layout.screenPadding)
                        .background(theme.background)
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
    @Themed private var theme: SupportTheme
    let availability: Availability?
    let strings: Strings

    var body: some View {
        if let availability {
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(availability.live ? Color.green : theme.textMuted)
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(strings.text(availability.live ? "chat.online" : "chat.away")).foregroundStyle(theme.text)
                    if !availability.live, let next = availability.nextOpening {
                        Text(backAt(next)).foregroundStyle(theme.textMuted)
                    }
                }
                Spacer()
            }
            .font(theme.font(.footnote))
            .padding(.horizontal, Layout.screenPadding)
            .padding(.vertical, 8)
            .background(theme.surface)
            .overlay(alignment: .bottom) { theme.border.frame(height: 1) }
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
    @Themed private var theme: SupportTheme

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
                SectionTitle(text: strings.text("chat.emailTitle"))
                Text(strings.text(model.isAway ? "chat.emailAway" : "chat.emailLive")).foregroundStyle(theme.textMuted)
                TextField(strings.text("request.email"), text: $model.emailDraft)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(theme.text)
                    .supportField(theme)
                if let problem = model.emailProblem {
                    ProblemText(text: problem)
                }
                HStack(spacing: 8) {
                    Button(strings.text(model.isSavingEmail ? "request.sending" : "chat.save")) {
                        Task { await model.saveEmail() }
                    }
                    .buttonStyle(PrimaryButtonStyle(theme: theme))
                    .disabled(model.isSavingEmail)
                    Button(strings.text("chat.notNow")) { model.dismissEmailPrompt() }
                        .buttonStyle(SecondaryButtonStyle(theme: theme))
                }
            }
        }
        .font(theme.font(.footnote))
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).strokeBorder(theme.border))
    }
}
#endif
