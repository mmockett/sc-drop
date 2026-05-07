import Foundation
import AppKit

/// Orchestrates uploads from any source (dock-icon drop, in-window drop, etc).
/// Owns no UI; views observe `activeUploads` to show progress.
///
/// The list is persisted to `~/Library/Application Support/SC Drop/uploads.json`
/// via `UploadHistoryStore`, capped at the most recent 50 entries.
@MainActor
final class UploadCoordinator: ObservableObject {
    static let shared = UploadCoordinator()

    struct ActiveUpload: Identifiable, Codable, Equatable {
        let id: UUID
        let filename: String
        let title: String
        let date: Date
        var status: Status

        init(
            id: UUID = UUID(),
            filename: String,
            title: String,
            status: Status,
            date: Date = Date()
        ) {
            self.id = id
            self.filename = filename
            self.title = title
            self.status = status
            self.date = date
        }

        enum Status: Codable, Equatable {
            case uploading
            case succeeded(url: String?)
            case failed(message: String)
        }
    }

    @Published private(set) var activeUploads: [ActiveUpload] = []

    init() {
        // Surface previously persisted uploads. In-flight states from the last
        // session are best treated as failed since the upload almost certainly
        // didn't complete; recovering the actual status would require a server
        // round-trip we don't have a way to make.
        let restored = UploadHistoryStore.load().map { upload -> ActiveUpload in
            if case .uploading = upload.status {
                return ActiveUpload(
                    id: upload.id,
                    filename: upload.filename,
                    title: upload.title,
                    status: .failed(message: "Interrupted by app quit."),
                    date: upload.date
                )
            }
            return upload
        }
        self.activeUploads = restored
    }

    /// Entry point for any source of file URLs. Filters non-existent paths,
    /// rejects unsupported types with a clear notification, and uploads each
    /// remaining file in sequence.
    func enqueue(_ urls: [URL]) {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return }

        let (allowed, rejected) = existing.reduce(into: ([URL](), [URL]())) { acc, url in
            if AllowedFileTypes.isAllowed(url) {
                acc.0.append(url)
            } else {
                acc.1.append(url)
            }
        }

        Task { await self.run(allowed: allowed, rejected: rejected) }
    }

    private func run(allowed: [URL], rejected: [URL]) async {
        await Notifier.shared.requestAuthorizationIfNeeded()

        for url in rejected {
            let filename = url.lastPathComponent
            let entry = ActiveUpload(
                filename: filename,
                title: filename,
                status: .failed(message: "Unsupported file type. Allowed: \(AllowedFileTypes.displaySummary)")
            )
            append(entry)
            Notifier.shared.notifyFailure(
                filename: filename,
                message: "Unsupported file type. SC Drop accepts \(AllowedFileTypes.displaySummary)."
            )
        }

        for url in allowed {
            await uploadOne(url: url)
        }
    }

    private func uploadOne(url: URL) async {
        let filename = url.lastPathComponent
        let title = pickTitle(for: url)

        let entry = ActiveUpload(filename: filename, title: title, status: .uploading)
        append(entry)
        let entryID = entry.id

        Notifier.shared.notifyStart(filename: filename)

        do {
            let track = try await SoundCloudUploader.shared.upload(
                fileURL: url,
                title: title,
                sharing: AppSettings.shared.sharing
            )
            updateStatus(id: entryID, status: .succeeded(url: track.permalink_url))
            Notifier.shared.notifySuccess(title: title, trackURL: track.permalink_url)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            updateStatus(id: entryID, status: .failed(message: message))
            Notifier.shared.notifyFailure(filename: filename, message: message)
        }
    }

    private func append(_ entry: ActiveUpload) {
        activeUploads.append(entry)
        if activeUploads.count > UploadHistoryStore.maxEntries {
            activeUploads.removeFirst(activeUploads.count - UploadHistoryStore.maxEntries)
        }
        UploadHistoryStore.save(activeUploads)
    }

    private func updateStatus(id: UUID, status: ActiveUpload.Status) {
        guard let idx = activeUploads.firstIndex(where: { $0.id == id }) else { return }
        activeUploads[idx].status = status
        UploadHistoryStore.save(activeUploads)
    }

    private func pickTitle(for url: URL) -> String {
        switch AppSettings.shared.nameStrategy {
        case .filename:
            return url.deletingPathExtension().lastPathComponent
        case .random:
            return RandomNamer.generate()
        }
    }
}
