import Foundation

/// A non-2xx answer (other than 401, which `APIClient` handles) as a `MotenyaError`.
enum ResponseMapping {
    static func error(status: Int, data: Data, headers: HTTPURLResponse) -> MotenyaError {
        let body = try? JSONDecoder().decode(ErrorAnswer.self, from: data)
        switch status {
        case 400:
            return invalid(code: body?.code ?? "INPUT_INVALID", field: body?.field)
        case 401:
            return .unauthenticated
        case 403:
            return .forbidden
        case 404:
            return body?.error == "unavailable" ? .unavailable : .notFound
        case 413:
            return .fileTooLarge
        case 429:
            return .rateLimited(retryAfter: headers.value(forHTTPHeaderField: HeaderName.retryAfter).flatMap { Int($0) })
        default:
            return .unexpectedResponse(status: status)
        }
    }

    static func invalid(code: String, field: String?) -> MotenyaError {
        switch code {
        case "SIGNATURE_INVALID": .signatureInvalid
        case "SIGNATURE_EXPIRED": .signatureExpired
        case "IDENTITY_MISSING": .identityMissing
        case "IDENTITY_MISMATCH": .identityMismatch
        case "FILE_TOO_LARGE": .fileTooLarge
        default: .invalidInput(code: code, field: field)
        }
    }
}

extension JSONDecoder {
    /// The widget API's timestamps are epoch milliseconds.
    static var widgetAPI: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}
