import Foundation

/// Whether the SDK offers to turn on notifications itself.
public enum MotenyaPushPermissionPrompt: Sendable, Equatable {
    /// The host app asks for permission (the default).
    case never
    /// After the user's first request or chat message, an inline card offers to turn notifications
    /// on; only its "Turn on" shows the system prompt. At most once per install.
    case afterFirstRequest
}

/// The inline "Get notified when we reply?" card, offered once per install right after a
/// successful first send, when push is on for this app and the user has not decided yet.
@MainActor
final class PushPromptModel: ObservableObject {
    static let shownKey = "app.motenya.sdk.pushPromptShown"

    @Published private(set) var isOffered = false
    // Not `@MainActor` in storage: see SupportViewModel.runtime (iOS 16/17 reflection crash).
    private let option: @Sendable () async -> MotenyaPushPermissionPrompt
    private let pushEnabled: Bool
    private let authorizer: any PushAuthorizer
    private let flags: DefaultsFlags

    init(option: @escaping @Sendable () async -> MotenyaPushPermissionPrompt, pushEnabled: Bool, authorizer: any PushAuthorizer, flags: DefaultsFlags) {
        self.option = option
        self.pushEnabled = pushEnabled
        self.authorizer = authorizer
        self.flags = flags
    }

    convenience init(context: SupportContext) {
        let runtime = context.runtime
        self.init(option: runtime.pushPromptOption, pushEnabled: context.config.pushEnabled, authorizer: runtime.pushAuthorizer, flags: runtime.flags)
    }

    /// A new request or a chat's first message just went through.
    func firstSendSucceeded() async {
        guard !isOffered, await option() == .afterFirstRequest, pushEnabled, !flags.isSet(Self.shownKey) else { return }
        guard await authorizer.isUndetermined() else { return }
        flags.set(Self.shownKey)
        isOffered = true
    }

    func turnOn() async {
        isOffered = false
        await authorizer.requestAndRegister()
    }

    func notNow() {
        isOffered = false
    }
}
