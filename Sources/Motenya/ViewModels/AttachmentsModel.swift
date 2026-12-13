import Foundation

/// Files picked for a new request, a reply or a chat message. Each is uploaded as soon as it is
/// picked; the message then goes with the uploaded ids. A file over the size limit, or one past the
/// per-message limit, is shown as refused and never uploaded (mirrors the web widget's picker).
@MainActor
final class AttachmentsModel: ObservableObject {
    static let maxFiles = 10
    static let maxBytes = 25 * 1024 * 1024

    enum Problem: Sendable, Equatable {
        case tooLarge, tooMany, rateLimited, failed
    }

    enum Status: Sendable, Equatable {
        case uploading
        case ready(AttachmentInfo)
        case failed(Problem)
    }

    struct PickedFile: Identifiable, Sendable, Equatable {
        let id: UUID
        let name: String
        let size: Int
        var status: Status
    }

    @Published private(set) var files: [PickedFile] = []
    private let upload: @Sendable (FileUpload) async throws -> AttachmentInfo
    private var uploads: [UUID: Task<Void, Never>] = [:]

    init(upload: @escaping @Sendable (FileUpload) async throws -> AttachmentInfo) {
        self.upload = upload
    }

    var readyAttachments: [AttachmentInfo] {
        files.compactMap { if case .ready(let info) = $0.status { info } else { nil } }
    }

    var readyIds: [String] { readyAttachments.map(\.id) }

    var isUploading: Bool { files.contains { $0.status == .uploading } }

    /// Every picked file uploaded (refused ones must be removed before sending).
    var canSend: Bool { files.allSatisfy { if case .ready = $0.status { true } else { false } } }

    func add(_ file: FileUpload) {
        let id = UUID()
        let taken = files.filter { if case .failed = $0.status { false } else { true } }.count
        let status: Status =
            if file.data.count > Self.maxBytes { .failed(.tooLarge) }
            else if taken >= Self.maxFiles { .failed(.tooMany) }
            else { .uploading }
        files.append(PickedFile(id: id, name: file.filename, size: file.data.count, status: status))
        guard status == .uploading else { return }
        uploads[id] = Task { [upload] in
            let outcome: Status
            do {
                outcome = .ready(try await upload(file))
            } catch MotenyaError.fileTooLarge {
                outcome = .failed(.tooLarge)
            } catch MotenyaError.rateLimited {
                outcome = .failed(.rateLimited)
            } catch {
                outcome = .failed(.failed)
            }
            self.finish(id, with: outcome)
        }
    }

    /// A file known to be over the limit before reading it.
    func refuseOversized(name: String, size: Int) {
        files.append(PickedFile(id: UUID(), name: name, size: size, status: .failed(.tooLarge)))
    }

    func remove(_ id: UUID) {
        uploads.removeValue(forKey: id)?.cancel()
        files.removeAll { $0.id == id }
    }

    /// The message went with its files.
    func clear() {
        uploads.values.forEach { $0.cancel() }
        uploads = [:]
        files = []
    }

    /// For tests: wait until every upload has finished.
    func waitForUploads() async {
        for task in uploads.values { await task.value }
    }

    private func finish(_ id: UUID, with status: Status) {
        uploads[id] = nil
        guard let index = files.firstIndex(where: { $0.id == id }), files[index].status == .uploading else { return }
        files[index].status = status
    }
}

extension Strings {
    func fileProblem(_ problem: AttachmentsModel.Problem) -> String {
        switch problem {
        case .tooLarge: text("files.tooLarge")
        case .tooMany: text("files.tooMany")
        case .rateLimited: text("files.rateLimited")
        case .failed: text("files.failed")
        }
    }
}
