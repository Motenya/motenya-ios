import Foundation

/// Why a Motenya call failed.
public enum MotenyaError: Error, Sendable, Equatable {
    /// `Motenya.configure(…)` has not been called.
    case notConfigured
    /// The arguments given to `Motenya.configure(…)` cannot work (e.g. a non-https base URL).
    case invalidConfiguration(reason: String)
    /// The widget is switched off: support is unavailable right now.
    case unavailable
    /// The request, ticket or file does not exist, or is not this user's.
    case notFound
    /// The stored visitor token or session is no longer valid and was forgotten.
    case credentialsLost
    /// The API refused a caller without credentials.
    case unauthenticated
    /// The app key is wrong, or the widget is not set up for this app (KB → Widget → Mobile apps).
    case forbidden
    /// Too many requests; try again after `retryAfter` seconds when known.
    case rateLimited(retryAfter: Int?)
    /// The API refused the input; `code` is the API's code (e.g. `EMAIL_INVALID`), `field` the field to fix.
    case invalidInput(code: String, field: String?)
    /// The identity JWT's signature does not match the widget's identity secret.
    case signatureInvalid
    /// The identity JWT is past its `exp`.
    case signatureExpired
    /// The identity JWT has neither `user_id` nor `email`.
    case identityMissing
    /// The identity JWT names a different user than the one already on file.
    case identityMismatch
    /// The file is larger than 25 MB.
    case fileTooLarge
    /// The network failed or the server could not be reached.
    case network
    /// The server answered something the SDK does not understand.
    case unexpectedResponse(status: Int)
}

extension MotenyaError {
    /// `error` as a `MotenyaError`; anything else (URLSession, decoding) is reported as `.network`.
    static func wrapping(_ error: any Error) -> MotenyaError {
        if let known = error as? MotenyaError { return known }
        if error is DecodingError { return .unexpectedResponse(status: 200) }
        return .network
    }
}
