#if canImport(UIKit)
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The picked files under a composer, each with its upload state and a remove button.
struct PickedFilesList: View {
    @ObservedObject var model: AttachmentsModel
    let strings: Strings

    var body: some View {
        ForEach(model.files) { file in
            HStack(spacing: 8) {
                Image(systemName: "paperclip").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.name).lineLimit(1).truncationMode(.middle)
                    switch file.status {
                    case .uploading:
                        Text(strings.text("files.uploading")).font(.caption).foregroundStyle(.secondary)
                    case .failed(let problem):
                        Text(strings.fileProblem(problem)).font(.caption).foregroundStyle(.red)
                    case .ready:
                        Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if file.status == .uploading { ProgressView() }
                Button { model.remove(file.id) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(strings.removeFile(file.name))
            }
        }
    }
}

/// "Attach files": photos from the library or any file.
struct AttachButton: View {
    @ObservedObject var model: AttachmentsModel
    let strings: Strings
    @State private var pickingPhotos = false
    @State private var pickingFiles = false
    @State private var photos: [PhotosPickerItem] = []

    var body: some View {
        Menu {
            Button { pickingPhotos = true } label: { Label(strings.text("files.photos"), systemImage: "photo") }
            Button { pickingFiles = true } label: { Label(strings.text("files.browse"), systemImage: "folder") }
        } label: {
            Image(systemName: "paperclip")
        }
        .accessibilityLabel(strings.text("files.attach"))
        .photosPicker(isPresented: $pickingPhotos, selection: $photos, maxSelectionCount: AttachmentsModel.maxFiles, matching: .images)
        .fileImporter(isPresented: $pickingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls { addFile(at: url) }
        }
        .onChange(of: photos) { items in
            guard !items.isEmpty else { return }
            photos = []
            Task { await addPhotos(items) }
        }
    }

    private func addPhotos(_ items: [PhotosPickerItem]) async {
        for (index, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let type = item.supportedContentTypes.first ?? .jpeg
            let name = "photo-\(index + 1).\(type.preferredFilenameExtension ?? "jpg")"
            model.add(FileUpload(filename: name, contentType: type.preferredMIMEType ?? "application/octet-stream", data: data))
        }
    }

    private func addFile(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        let name = url.lastPathComponent
        if let size = values?.fileSize, size > AttachmentsModel.maxBytes {
            model.refuseOversized(name: name, size: size)
            return
        }
        guard let data = try? Data(contentsOf: url) else { return }
        let type = values?.contentType ?? UTType(filenameExtension: url.pathExtension)
        model.add(FileUpload(filename: name, contentType: type?.preferredMIMEType ?? "application/octet-stream", data: data))
    }
}

/// A message's attachments; tapping one downloads it and offers to share or open it.
struct MessageAttachments: View {
    let attachments: [AttachmentInfo]
    let strings: Strings
    let download: (AttachmentInfo) async -> URL?
    @State private var downloading: String?
    @State private var shared: IdentifiedURL?

    var body: some View {
        ForEach(attachments) { attachment in
            let name = attachment.filename ?? strings.text("files.unnamed")
            Button {
                Task {
                    downloading = attachment.id
                    defer { downloading = nil }
                    if let url = await download(attachment) { shared = IdentifiedURL(url: url) }
                }
            } label: {
                HStack(spacing: 6) {
                    if downloading == attachment.id { ProgressView() } else { Image(systemName: "arrow.down.doc") }
                    Text(name).lineLimit(1).truncationMode(.middle)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.size), countStyle: .file))
                        .foregroundStyle(.secondary)
                }
                .font(.footnote)
            }
            .buttonStyle(.borderless)
            .disabled(downloading != nil)
            .accessibilityLabel(strings.download(name))
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
    }
}
#endif
