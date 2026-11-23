import Foundation

/// Downloaded attachments, kept as files so they can be shared or opened; wiped on logout.
struct AttachmentFileCache: Sendable {
    let directory: URL

    init(widgetId: String, root: URL = FileManager.default.temporaryDirectory) {
        directory = root
            .appendingPathComponent("Motenya", isDirectory: true)
            .appendingPathComponent(PercentEncoding.uriComponent(widgetId), isDirectory: true)
    }

    /// Saves `data` under a folder of its own (so names never clash) and returns the file.
    func save(_ data: Data, attachmentId: String, filename: String) throws -> URL {
        let folder = directory.appendingPathComponent(PercentEncoding.uriComponent(attachmentId), isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(Self.safeName(filename), isDirectory: false)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        return file
    }

    func wipe() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The last path component only, never empty, never hidden.
    static func safeName(_ filename: String) -> String {
        let last = filename.split(separator: "/").last.map(String.init) ?? ""
        let trimmed = last.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        return trimmed.isEmpty ? "file" : trimmed
    }
}
