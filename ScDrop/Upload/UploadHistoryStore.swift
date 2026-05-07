import Foundation

/// On-disk persistence for the recent-uploads list. Stores a JSON array of
/// upload records at `~/Library/Application Support/SC Drop/uploads.json`.
/// Reads and writes are best-effort: I/O failures are logged via `print`
/// rather than thrown, since the recent-uploads list is convenience data and
/// shouldn't break the app if the disk is full or the file is corrupt.
enum UploadHistoryStore {
    static let maxEntries = 50

    private static let fileURL: URL = {
        let fm = FileManager.default
        let base = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("SC Drop", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("uploads.json")
    }()

    static func load() -> [UploadCoordinator.ActiveUpload] {
        guard
            let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder.iso8601.decode([UploadCoordinator.ActiveUpload].self, from: data)
        else { return [] }
        return decoded
    }

    static func save(_ uploads: [UploadCoordinator.ActiveUpload]) {
        let trimmed = Array(uploads.suffix(maxEntries))
        do {
            let data = try JSONEncoder.iso8601.encode(trimmed)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("UploadHistoryStore: failed to save uploads: \(error)")
        }
    }
}

private extension JSONEncoder {
    static let iso8601: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
}

private extension JSONDecoder {
    static let iso8601: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
