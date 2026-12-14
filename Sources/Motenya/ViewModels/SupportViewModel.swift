import Foundation

/// The support UI's root: loads the widget's config once, then hands every screen its context.
@MainActor
final class SupportViewModel: ObservableObject {
    enum State {
        case loading
        /// The widget is off.
        case unavailable
        case failed
        case ready(SupportContext)
    }

    @Published private(set) var state: State = .loading
    // No `@MainActor` or typed throws in a stored function type: the iOS 16/17 runtime has no
    // metadata for them, and `objectWillChange` reflects every field (crash on null metadata).
    private let runtime: () throws -> MotenyaRuntime

    init(runtime: @escaping () throws -> MotenyaRuntime = { try Motenya.requireRuntime() }) {
        self.runtime = runtime
    }

    func load() async {
        if case .ready = state { return }
        state = .loading
        do {
            let runtime = try runtime()
            let config = try await runtime.api.config()
            state = .ready(SupportContext(runtime: runtime, config: config))
            await runtime.push.configLoaded(config)
            await runtime.badge.refresh()
        } catch let error as MotenyaError {
            if error == .notConfigured {
                MotenyaLog.configuration.fault("Motenya.configure(…) must be called before showing support.")
            }
            state = error == .unavailable ? .unavailable : .failed
        } catch {
            state = .failed
        }
    }
}
