import Foundation

/// Keychain items outlive an uninstall on iOS, so a reinstalled app would pick up the previous
/// install's tokens. On the first launch after install (no flag in UserDefaults, which an uninstall
/// does remove) the widget's items are wiped, then the flag is set.
enum InstallGuard {
    static func flagKey(widgetId: String) -> String { "app.motenya.sdk.installed.\(widgetId)" }

    static func wipeIfFirstLaunch(store: any SecureStore, widgetId: String, defaults: UserDefaults) {
        let flag = flagKey(widgetId: widgetId)
        guard !defaults.bool(forKey: flag) else { return }
        for key in CredentialStore.storageKeys(widgetId: widgetId) {
            do {
                try store.remove(key)
            } catch {
                // Leave the flag unset so the next launch tries again.
                MotenyaLog.storage.error("Could not clear a previous install's Keychain item")
                return
            }
        }
        defaults.set(true, forKey: flag)
    }
}
