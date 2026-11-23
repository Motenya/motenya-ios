import os

/// Developer-facing logs. Never log tokens, JWTs, the app key, emails, names or message text.
enum MotenyaLog {
    static let configuration = Logger(subsystem: "app.motenya.sdk", category: "configuration")
    static let network = Logger(subsystem: "app.motenya.sdk", category: "network")
    static let storage = Logger(subsystem: "app.motenya.sdk", category: "storage")
    static let chat = Logger(subsystem: "app.motenya.sdk", category: "chat")
    static let push = Logger(subsystem: "app.motenya.sdk", category: "push")
}
