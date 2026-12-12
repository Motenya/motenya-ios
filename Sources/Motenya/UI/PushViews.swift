#if canImport(UIKit)
import SwiftUI
import UIKit
import UserNotifications

/// "Get notified when we reply?" [Turn on] [Not now].
struct PushPromptCard: View {
    @ObservedObject var model: PushPromptModel
    let strings: Strings
    @Themed private var theme: SupportTheme

    var body: some View {
        if model.isOffered {
            VStack(alignment: .leading, spacing: 8) {
                Label(strings.text("push.title"), systemImage: "bell.badge")
                    .font(theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(theme.text)
                HStack(spacing: 8) {
                    Button(strings.text("push.turnOn")) { Task { await model.turnOn() } }
                        .buttonStyle(PrimaryButtonStyle(theme: theme))
                    Button(strings.text("chat.notNow")) { model.notNow() }
                        .buttonStyle(SecondaryButtonStyle(theme: theme))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).strokeBorder(theme.border))
        }
    }
}

/// Records which ticket support shows, so a push for it is not shown on top of it.
private struct VisibleTicketModifier: ViewModifier {
    let number: Int?
    @State private var tracked: Int?

    func body(content: Content) -> some View {
        content
            .onAppear { track(number) }
            .onDisappear { track(nil) }
            .onChange(of: number) { track($0) }
    }

    private func track(_ new: Int?) {
        guard new != tracked else { return }
        if let tracked { VisibleTickets.disappeared(tracked) }
        if let new { VisibleTickets.appeared(new) }
        tracked = new
    }
}

extension View {
    func showsTicket(_ number: Int?) -> some View {
        modifier(VisibleTicketModifier(number: number))
    }
}

/// The modal support screen, so a tapped push can replace one already on screen.
final class MotenyaHostingController: UIHostingController<MotenyaSupportView?> {}

public extension Motenya {
    /// For `userNotificationCenter(_:didReceive:)`: when the tapped notification is Motenya's,
    /// presents support on that ticket over the key window's top view controller and returns true.
    /// Nonisolated, so a Swift 6 delegate can pass the response on.
    @discardableResult
    nonisolated static func handleNotificationResponse(_ response: UNNotificationResponse) async -> Bool {
        guard let notification = notification(in: response.notification.request.content.userInfo) else { return false }
        await presentTicket(notification.ticketNumber)
        return true
    }

    private static func presentTicket(_ number: Int) {
        let entry = MotenyaEntryPoint.ticket(number: number)
        guard let top = topViewController() else { return }
        if let support = top as? MotenyaHostingController, let presenter = support.presentingViewController {
            support.dismiss(animated: false) { present(from: presenter, entry: entry) }
        } else {
            present(from: top, entry: entry)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
#endif
