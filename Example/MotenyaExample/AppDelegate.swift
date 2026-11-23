import Motenya
import UIKit
import UserNotifications

/// Push wiring: forward the APNs token and let Motenya handle its own notifications. (The example
/// has no push entitlement, so registration fails quietly unless you add one.)
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Motenya.registerDeviceToken(deviceToken)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if await Motenya.handleNotificationResponse(response) { return }
        // Not Motenya's: handle your own notifications here.
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await Motenya.notificationPresentationOptions(for: notification) ?? [.banner, .sound]
    }
}
