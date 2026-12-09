import Foundation

/// Keeps the server's push registration in step with the device token and the caller's credential.
/// A device is registered once there is a token, a credential and push is on for this app; again
/// whenever the token or the credential changes (registering is idempotent). The device token is
/// never logged.
actor PushRegistrar {
    private let api: APIClient
    private let badgeEnabled: @Sendable () async -> Bool
    /// `config.app.push`; nil until a config has been read.
    private var pushEnabled: Bool?

    init(api: APIClient, badgeEnabled: @escaping @Sendable () async -> Bool) {
        self.api = api
        self.badgeEnabled = badgeEnabled
    }

    /// The host app's new device token (hex). Kept even while push is off, for a later config.
    func setDeviceToken(_ token: String) async {
        await api.credentials.setPushToken(token)
        await api.ensureSession()
        await sync()
    }

    /// A config was read (the support UI opened): push may have been turned on or off.
    func configLoaded(_ config: WidgetConfig) async {
        pushEnabled = config.pushEnabled
        await sync()
    }

    /// Registers the device when everything it needs is there; otherwise waits for the next trigger.
    func sync() async {
        guard let token = await api.credentials.pushToken(), await api.credentials.credential() != nil else { return }
        if pushEnabled == nil {
            // Registration usually happens at launch, before support has read the config.
            pushEnabled = (try? await api.config())?.pushEnabled
        }
        guard pushEnabled == true else { return }
        do {
            try await api.registerPushDevice(token: token, badge: await badgeEnabled())
        } catch {
            MotenyaLog.push.error("Registering the device for push failed")
        }
    }

    /// Before logout: the server stops pushing this user's replies to this device.
    func removeRegistration() async {
        guard let token = await api.credentials.pushToken(), await api.credentials.credential() != nil else { return }
        do {
            try await api.removePushDevice(token: token)
        } catch {
            MotenyaLog.push.error("Removing the device's push registration failed")
        }
    }

    /// The host app no longer wants Motenya pushes on this device.
    func unregister() async {
        await removeRegistration()
        await api.credentials.setPushToken(nil)
    }
}

extension Data {
    /// An APNs device token as the API takes it: lowercase hex.
    var hexEncodedString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
