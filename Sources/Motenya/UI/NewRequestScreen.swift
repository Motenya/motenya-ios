#if canImport(UIKit)
import SwiftUI

struct NewRequestScreen: View {
    @StateObject private var model: NewRequestViewModel
    let openTicket: (Int) -> Void

    init(context: SupportContext, openTicket: @escaping (Int) -> Void) {
        _model = StateObject(wrappedValue: NewRequestViewModel(context: context))
        self.openTicket = openTicket
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        Group {
            if case .sent(let number) = model.state {
                sent(number)
            } else {
                form
            }
        }
        .navigationTitle(strings.text("request.new"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private var form: some View {
        Form {
            if model.needsContact {
                Section {
                    TextField(strings.text("request.email"), text: $model.email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(strings.text("request.name"), text: $model.name)
                        .textContentType(.name)
                }
            }
            Section {
                TextField(strings.text("request.subject"), text: $model.subject)
                TextField(strings.text("request.message"), text: $model.message, axis: .vertical)
                    .lineLimit(6...16)
            }
            Section {
                PickedFilesList(model: model.attachments, strings: strings)
                AttachButton(model: model.attachments, strings: strings)
            }
            Section {
                if case .editing(let problem?) = model.state {
                    Text(problem).foregroundStyle(.red)
                }
                Button {
                    Task { await model.send() }
                } label: {
                    Text(strings.text(model.state == .sending ? "request.sending" : "request.send"))
                        .frame(maxWidth: .infinity)
                }
                .disabled(!model.canSend)
            }
        }
    }

    private func sent(_ number: Int) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(Color.accentColor)
            Text(strings.text("request.received")).multilineTextAlignment(.center)
            Text(strings.requestNumber(number)).foregroundStyle(.secondary)
            Button(strings.text("request.open")) { openTicket(number) }
                .buttonStyle(.borderedProminent)
            PushPromptCard(model: model.pushPrompt, strings: strings)
        }
        .padding()
    }
}
#endif
