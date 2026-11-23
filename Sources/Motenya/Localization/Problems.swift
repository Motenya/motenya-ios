import Foundation

/// User-facing wording for failures, per screen (mirrors the web widget's `fieldProblem`,
/// `replyProblem` and friends).
extension Strings {
    /// The new-request form and a chat's first message.
    func formProblem(_ error: MotenyaError) -> String {
        switch error {
        case .invalidInput(let code, let field): fieldProblem(field: field, code: code)
        case .fileTooLarge: fieldProblem(field: nil, code: "FILE_TOO_LARGE")
        case .rateLimited: text("request.rateLimited")
        case .unavailable: text("support.unavailable")
        default: text("request.failed")
        }
    }

    /// A reply, "Mark as resolved", the chat email.
    func actionProblem(_ error: MotenyaError) -> String {
        switch error {
        case .invalidInput(let code, _): replyProblem(code: code)
        case .fileTooLarge: replyProblem(code: "FILE_TOO_LARGE")
        case .rateLimited: text("reply.rateLimited")
        case .notFound: text("request.notFound")
        default: text("action.failed")
        }
    }

    func emailProblem(_ error: MotenyaError) -> String {
        if case .invalidInput(let code, _) = error { return fieldProblem(field: "email", code: code) }
        return actionProblem(error)
    }

    func fieldProblem(field: String?, code: String) -> String {
        if field == "email" || code == "EMAIL_INVALID" { return text("field.email") }
        if field == "name" { return text("field.name") }
        switch code {
        case "SUBJECT_EMPTY": return text("field.subjectEmpty")
        case "SUBJECT_TOO_LONG": return text("field.subjectTooLong")
        case "BODY_EMPTY": return text("field.bodyEmpty")
        case "BODY_TOO_LONG": return text("field.bodyTooLong")
        case _ where Self.isFileCode(code): return text("field.file")
        default: return text("field.other")
        }
    }

    func replyProblem(code: String) -> String {
        switch code {
        case "BODY_EMPTY": text("reply.bodyEmpty")
        case "BODY_TOO_LONG": text("reply.bodyTooLong")
        case _ where Self.isFileCode(code): text("field.file")
        default: text("reply.other")
        }
    }

    private static func isFileCode(_ code: String) -> Bool {
        code == "ATTACHMENT_NOT_FOUND" || code == "TOO_MANY_ATTACHMENTS" || code == "FILE_TOO_LARGE"
    }
}
