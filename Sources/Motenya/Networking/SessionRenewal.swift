import Foundation

/// Gets a fresh session from the host app's JWT provider, at most once at a time: concurrent
/// callers that all saw their session end share one `identify`.
actor SessionRenewal {
    typealias JWTSource = @Sendable () async -> String?
    typealias Identify = @Sendable (String) async throws -> Void

    private let jwtSource: JWTSource
    private var inFlight: Task<Bool, Never>?

    init(jwtSource: @escaping JWTSource) {
        self.jwtSource = jwtSource
    }

    /// Whether a new session was opened.
    func renew(using identify: @escaping Identify) async -> Bool {
        if let inFlight { return await inFlight.value }
        let source = jwtSource
        let task = Task<Bool, Never> {
            guard let jwt = await source() else { return false }
            do {
                try await identify(jwt)
                return true
            } catch {
                MotenyaLog.network.error("Re-identifying with the JWT provider's token failed")
                return false
            }
        }
        inFlight = task
        let renewed = await task.value
        inFlight = nil
        return renewed
    }
}
