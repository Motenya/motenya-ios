#if canImport(UIKit)
import SwiftUI

struct NewRequestScreen: View {
    @StateObject private var model: NewRequestViewModel
    @Themed private var theme: SupportTheme
    let openTicket: (Int) -> Void

    init(context: SupportContext, openTicket: @escaping (Int) -> Void) {
        _model = StateObject(wrappedValue: NewRequestViewModel(context: context))
        self.openTicket = openTicket
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                if case .sent(let number) = model.state {
                    received(number)
                } else {
                    form
                }
            }
            .padding(Layout.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .supportScreen(theme)
        .navigationTitle(strings.text("request.new"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    @ViewBuilder
    private var form: some View {
        if model.needsContact {
            LabeledField(label: strings.text("request.email")) {
                TextField("", text: $model.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .supportField(theme)
            }
            LabeledField(label: strings.text("request.name")) {
                TextField("", text: $model.name).textContentType(.name).supportField(theme)
            }
        }
        LabeledField(label: strings.text("request.subject")) {
            TextField("", text: $model.subject).supportField(theme)
        }
        LabeledField(label: strings.text("request.message")) {
            TextField("", text: $model.message, axis: .vertical)
                .lineLimit(6...16)
                .supportField(theme)
        }
        if !model.attachments.files.isEmpty {
            SupportCard {
                PickedFilesList(model: model.attachments, strings: strings).padding(12)
            }
        }
        AttachButton(model: model.attachments, strings: strings, labelled: true)
        if case .editing(let problem?) = model.state {
            ProblemText(text: problem)
        }
        Button(strings.text(model.state == .sending ? "request.sending" : "request.send")) {
            Task { await model.send() }
        }
        .buttonStyle(PrimaryButtonStyle(theme: theme))
        .disabled(!model.canSend)
        .padding(.top, 4)
    }

    private func received(_ number: Int) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(theme.accentText)
                .frame(width: 72, height: 72)
                .background(Circle().fill(theme.accentSoft))
                .accessibilityHidden(true)
            Text(strings.text("request.receivedTitle"))
                .font(theme.font(.title2, weight: .semibold))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            Text(strings.requestNumber(number)).font(theme.font(.subheadline, weight: .medium)).foregroundStyle(theme.textMuted)
            Text(strings.text(model.context.config.emailsReplies ? "request.receivedNote" : "request.receivedNoteHere"))
                .font(theme.font(.subheadline))
                .foregroundStyle(theme.textMuted)
                .multilineTextAlignment(.center)
            PushPromptCard(model: model.pushPrompt, strings: strings).padding(.top, 8)
            Button(strings.text("request.open")) { openTicket(number) }
                .buttonStyle(PrimaryButtonStyle(theme: theme))
                .padding(.top, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
    }
}
#endif
