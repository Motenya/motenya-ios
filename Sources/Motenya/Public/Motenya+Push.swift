import Foundation
import os
import UserNotifications

public extension Motenya {
    /// Hand over the token from `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`.
    /// It is kept in the Keychain and registered once the user has a request, a chat or a session,
    /// and push is on for this app (KB → Widget → Mobile apps). Safe to call on every launch.
    static func registerDeviceToken(_ deviceToken: Data) {
        let token = deviceToken.hexEncodedString
        guard let runtime else {
            pendingDeviceToken = token
            return
        }
        Task { await runtime.push.setDeviceToken(token) }
    }

    /// Stops Motenya pushes to this device and forgets the token.
    static func unregisterDeviceToken() async {
        pendingDeviceToken = nil
        await runtime?.push.unregister()
    }

    /// Whether `userInfo` is a Motenya push for the configured widget. Callable from any thread.
    nonisolated static func isMotenyaNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        notification(in: userInfo) != nil
    }

    /// For `userNotificationCenter(_:willPresent:)`: `[]` while support shows that ticket, the
    /// usual banner, list and sound (plus badge with `showsUnreadBadge`) otherwise; nil when the
    /// notification is not Motenya's. Nonisolated, so a Swift 6 delegate can pass the notification on.
    nonisolated static func notificationPresentationOptions(for notification: UNNotification) async -> UNNotificationPresentationOptions? {
        let parsed = MotenyaNotification.parse(notification.request.content.userInfo)
        let widgetId = configuredWidgetId.withLock { $0 }
        let decision = await MainActor.run {
            PushPresentation.decide(parsed, configuredWidgetId: widgetId, visibleTickets: VisibleTickets.current, badgeEnabled: showsUnreadBadge)
        }
        switch decision {
        case .notOurs: return nil
        case .suppress: return []
        case .show(let badge): return badge ? [.banner, .list, .sound, .badge] : [.banner, .list, .sound]
        }
    }

    // MARK: Internal

    /// The configured widget's id, readable off the main actor by the notification helpers.
    internal nonisolated static let configuredWidgetId = OSAllocatedUnfairLock<String?>(initialState: nil)

    /// The notification's Motenya part when it is for the configured widget.
    internal nonisolated static func notification(in userInfo: [AnyHashable: Any]) -> MotenyaNotification? {
        guard let notification = MotenyaNotification.parse(userInfo), notification.widgetId == configuredWidgetId.withLock({ $0 }) else { return nil }
        return notification
    }

    internal static var livePushOptions: MotenyaRuntime.PushOptions {
        MotenyaRuntime.PushOptions(
            authorizer: SystemPushAuthorizer(),
            badgeSetter: SystemBadgeSetter(),
            badgeEnabled: { await MainActor.run { Motenya.showsUnreadBadge } },
            promptOption: { await Motenya.pushPermissionPrompt }
        )
    }
}
