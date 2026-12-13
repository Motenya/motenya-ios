#if canImport(UIKit)
import SwiftUI

/// One thread message: the user's own on the trailing side in the accent, the team's on the
/// surface beside the KB's initial.
struct MessageRow: View {
    @Themed private var theme: SupportTheme
    let message: ThreadMessage
    let context: SupportContext
    let download: (AttachmentInfo) async -> URL?

    private var isOwn: Bool { message.author == .customer }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isOwn {
                Spacer(minLength: 48)
            } else {
                Avatar(name: context.kbName)
            }
            VStack(alignment: isOwn ? .trailing : .leading, spacing: 4) {
                Text("\(isOwn ? context.strings.text("thread.you") : context.kbName) · \(message.createdAt.formatted(.dateTime.day().month().hour().minute().locale(context.locale)))")
                    .font(theme.font(.caption))
                    .foregroundStyle(theme.textMuted)
                VStack(alignment: .leading, spacing: 6) {
                    messageBody
                    MessageAttachments(
                        attachments: message.attachments,
                        strings: context.strings,
                        color: isOwn ? theme.onAccent : theme.accentText,
                        download: download
                    )
                }
                .foregroundStyle(isOwn ? theme.onAccent : theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(bubble.fill(isOwn ? theme.accent : theme.surface))
                .overlay(bubble.stroke(isOwn ? Color.clear : theme.border))
            }
            if !isOwn { Spacer(minLength: 48) }
        }
    }

    /// Rounded, with a small corner where it points at its author.
    private var bubble: BubbleShape {
        BubbleShape(radius: max(theme.radius + 4, 8), tail: isOwn ? .bottomTrailing : .bottomLeading)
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

/// The team's initial in a soft accent circle.
private struct Avatar: View {
    @Themed private var theme: SupportTheme
    let name: String

    var body: some View {
        Text(name.first.map { String($0).uppercased() } ?? "?")
            .font(theme.font(.footnote, weight: .semibold))
            .foregroundStyle(theme.accentText)
            .frame(width: 28, height: 28)
            .background(Circle().fill(theme.accentSoft))
            .accessibilityHidden(true)
    }
}

/// A rounded rectangle with one small corner.
struct BubbleShape: Shape {
    enum Tail { case bottomLeading, bottomTrailing }

    let radius: CGFloat
    let tail: Tail

    func path(in rect: CGRect) -> Path {
        let big = min(radius, rect.height / 2, rect.width / 2)
        let small = min(4, big)
        let topLeft = big, topRight = big
        let bottomRight = tail == .bottomTrailing ? small : big
        let bottomLeft = tail == .bottomLeading ? small : big
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + topLeft, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - topRight, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - topRight, y: rect.minY + topRight), radius: topRight, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRight))
        path.addArc(center: CGPoint(x: rect.maxX - bottomRight, y: rect.maxY - bottomRight), radius: bottomRight, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + bottomLeft, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + bottomLeft, y: rect.maxY - bottomLeft), radius: bottomLeft, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topLeft))
        path.addArc(center: CGPoint(x: rect.minX + topLeft, y: rect.minY + topLeft), radius: topLeft, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// A message list scrolled to the newest.
struct MessageList<Header: View, Footer: View>: View {
    let messages: [ThreadMessage]
    let context: SupportContext
    let download: (AttachmentInfo) async -> URL?
    /// A line under the first message (the user's own, so on the trailing side).
    var firstMessageNote: String?
    @ViewBuilder let header: () -> Header
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    header()
                    ForEach(messages) { message in
                        MessageRow(message: message, context: context, download: download)
                        if let firstMessageNote, message.id == messages.first?.id {
                            HintText(text: firstMessageNote)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    footer()
                    Color.clear.frame(height: 1).id(Self.bottom)
                }
                .padding(Layout.screenPadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            .onChange(of: messages.count) { _ in
                withAnimation { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
        }
    }

    private static var bottom: String { "motenya.bottom" }
}

/// Pinned under a conversation: attach, the text field, and a filled send button.
struct Composer: View {
    @Themed private var theme: SupportTheme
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
        VStack(alignment: .leading, spacing: 8) {
            if let problem {
                ProblemText(text: problem)
            }
            PickedFilesList(model: attachments, strings: strings)
            HStack(alignment: .bottom, spacing: 8) {
                AttachButton(model: attachments, strings: strings)
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .foregroundStyle(theme.text)
                    .supportField(theme, shape: .composer)
                Button(action: send) {
                    Group {
                        if isSending {
                            ProgressView().tint(theme.onAccent)
                        } else {
                            Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold))
                        }
                    }
                    .foregroundStyle(theme.onAccent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(theme.accent))
                    .opacity(canSend ? 1 : 0.45)
                }
                .disabled(!canSend)
                .accessibilityLabel(sendLabel)
            }
        }
        .padding(.horizontal, Layout.screenPadding)
        .padding(.vertical, 10)
        .background(theme.background)
        .overlay(alignment: .top) { theme.border.frame(height: 1) }
    }
}
#endif
