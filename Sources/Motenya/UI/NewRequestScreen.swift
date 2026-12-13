#if canImport(UIKit)
import SwiftUI

struct NewRequestScreen: View {
    @StateObject private var model: NewRequestViewModel
    @Themed private var theme: SupportTheme
    let openThread: (TicketThread) -> Void

    init(context: SupportContext, openThread: @escaping (TicketThread) -> Void) {
        _model = StateObject(wrappedValue: NewRequestViewModel(context: context))
        self.openThread = openThread
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                form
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
            Task {
                if let thread = await model.send() { openThread(thread) }
            }
        }
        .buttonStyle(PrimaryButtonStyle(theme: theme))
        .disabled(!model.canSend)
        .padding(.top, 4)
    }
}
#endif
