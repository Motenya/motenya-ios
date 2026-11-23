import Foundation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

/// Sets the app icon badge. Tests inject a fake.
protocol BadgeSetter: Sendable {
    func setBadgeCount(_ count: Int) async
}

/// Asks for notification permission. Tests inject a fake.
protocol PushAuthorizer: Sendable {
    /// The user has not decided yet (so asking would show the system prompt).
    func isUndetermined() async -> Bool
    /// The system prompt, then APNs registration if granted (the token reaches the app delegate).
    func requestAndRegister() async
}

/// The app icon badge equals the unread count, only when the host app opted in.
struct BadgeController: Sendable {
    let api: APIClient
    let setter: any BadgeSetter
    let isEnabled: @Sendable () async -> Bool

    /// After support opened or closed, or a thread was read.
    func refresh() async {
        guard await isEnabled(), let unread = try? await api.unread() else { return }
        await setter.setBadgeCount(unread.count)
    }

    /// After logout nothing is unread for this device.
    func clear() async {
        guard await isEnabled() else { return }
        await setter.setBadgeCount(0)
    }
}

struct SystemBadgeSetter: BadgeSetter {
    func setBadgeCount(_ count: Int) async {
        do {
            try await UNUserNotificationCenter.current().setBadgeCount(count)
        } catch {
            MotenyaLog.push.error("Setting the badge failed")
        }
    }
}

struct SystemPushAuthorizer: PushAuthorizer {
    func isUndetermined() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
    }

    func requestAndRegister() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return }
        await Self.registerForRemoteNotifications()
    }

    @MainActor
    private static func registerForRemoteNotifications() {
        #if canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }
}
