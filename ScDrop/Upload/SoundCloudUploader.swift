import Foundation
import UniformTypeIdentifiers

/// Uploads a single audio file to the SoundCloud `/tracks` endpoint.
/// Builds the `multipart/form-data` body on disk so very large files can be
/// streamed by `URLSession` without being loaded into memory.
final class SoundCloudUploader {
    static let shared = SoundCloudUploader()

    private static let endpoint = URL(string: "https://api.soundcloud.com/tracks")!

    struct UploadedTrack: Decodable {
        let id: Int?
        let permalink_url: String?
        let title: String?
    }

    enum UploadError: LocalizedError {
        case fileMissing(URL)
        case bodyWriteFailed
        case httpError(status: Int, body: String)
        case quotaExceeded(message: String)
        case decodeFailed

        var errorDescription: String? {
            switch self {
            case .fileMissing(let url):
                return "File not found: \(url.path)"
            case .bodyWriteFailed:
                return "Could not assemble the upload body."
            case .httpError(let status, let body):
                return "Upload failed (\(status)): \(body)"
            case .quotaExceeded(let message):
                return "SoundCloud upload quota reached. \(message)"
            case .decodeFailed:
                return "Could not parse SoundCloud response."
            }
        }
    }

    /// Uploads `fileURL` with the given `title` and `sharing` mode. Reuses an
    /// existing access token; on a 401 it refreshes once and retries.
    @MainActor
    func upload(fileURL: URL, title: String, sharing: SharingMode) async throws -> UploadedTrack {
        let token = try await SoundCloudAuth.shared.validAccessToken()
        do {
            return try await performUpload(fileURL: fileURL, title: title, sharing: sharing, accessToken: token)
        } catch UploadError.httpError(status: 401, _) {
            let refreshed = try await SoundCloudAuth.shared.forceRefresh()
            return try await performUpload(fileURL: fileURL, title: title, sharing: sharing, accessToken: refreshed)
        }
    }

    private func performUpload(
        fileURL: URL,
        title: String,
        sharing: SharingMode,
        accessToken: String
    ) async throws -> UploadedTrack {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw UploadError.fileMissing(fileURL)
        }

        let boundary = "scdrop-\(UUID().uuidString)"
        let bodyURL = try writeMultipartBody(
            boundary: boundary,
            fileURL: fileURL,
            title: title,
            sharing: sharing
        )
        defer { try? FileManager.default.removeItem(at: bodyURL) }

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Accept")
        request.setValue("OAuth \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: bodyURL)
        guard let http = response as? HTTPURLResponse else {
            throw UploadError.httpError(status: -1, body: "no http response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw Self.classifyError(status: http.statusCode, body: body)
        }
        guard let track = try? JSONDecoder().decode(UploadedTrack.self, from: data) else {
            throw UploadError.decodeFailed
        }
        return track
    }

    /// Inspects an HTTP error from `/tracks` and turns it into a more specific
    /// `UploadError` when we can. SoundCloud returns 402/403/422 for quota
    /// situations and includes a human-readable string in the body, so we look
    /// for the common quota signals across status codes rather than relying on
    /// a single one.
    private static func classifyError(status: Int, body: String) -> UploadError {
        let lower = body.lowercased()
        let quotaSignals = [
            "quota",
            "upload limit",
            "monthly upload",
            "exceed",
            "out of upload"
        ]
        if quotaSignals.contains(where: { lower.contains($0) }) {
            let message = extractErrorMessage(from: body)
                ?? "Upgrade to SoundCloud Next or wait for your monthly quota to reset."
            return .quotaExceeded(message: message)
        }
        return .httpError(status: status, body: body)
    }

    /// Pulls a user-facing string out of common SoundCloud error response
    /// shapes, e.g. `{"errors":[{"error_message":"..."}]}` or `{"message":"..."}`.
    private static func extractErrorMessage(from body: String) -> String? {
        guard let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        if let message = json["message"] as? String, !message.isEmpty {
            return message
        }
        if let errors = json["errors"] as? [[String: Any]],
           let first = errors.first,
           let message = (first["error_message"] ?? first["message"]) as? String,
           !message.isEmpty {
            return message
        }
        if let error = json["error"] as? String, !error.isEmpty {
            return error
        }
        return nil
    }

    private func writeMultipartBody(
        boundary: String,
        fileURL: URL,
        title: String,
        sharing: SharingMode
    ) throws -> URL {
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("scdrop-upload-\(UUID().uuidString).bin")
        FileManager.default.createFile(atPath: tmpURL.path, contents: nil, attributes: nil)
        guard let handle = try? FileHandle(forWritingTo: tmpURL) else {
            throw UploadError.bodyWriteFailed
        }
        defer { try? handle.close() }

        func writeString(_ s: String) throws {
            guard let d = s.data(using: .utf8) else { throw UploadError.bodyWriteFailed }
            try handle.write(contentsOf: d)
        }

        func writeField(name: String, value: String) throws {
            try writeString("--\(boundary)\r\n")
            try writeString("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            try writeString("\(value)\r\n")
        }

        try writeField(name: "track[title]", value: title)
        try writeField(name: "track[sharing]", value: sharing.apiValue)

        try writeString("--\(boundary)\r\n")
        try writeString("Content-Disposition: form-data; name=\"track[asset_data]\"; filename=\"\(fileURL.lastPathComponent)\"\r\n")
        try writeString("Content-Type: \(mimeType(for: fileURL))\r\n\r\n")

        guard let input = InputStream(url: fileURL) else { throw UploadError.bodyWriteFailed }
        input.open()
        defer { input.close() }
        let bufferSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while input.hasBytesAvailable {
            let read = input.read(&buffer, maxLength: bufferSize)
            if read < 0 { throw UploadError.bodyWriteFailed }
            if read == 0 { break }
            try handle.write(contentsOf: Data(bytes: buffer, count: read))
        }

        try writeString("\r\n--\(boundary)--\r\n")
        return tmpURL
    }

    private func mimeType(for url: URL) -> String {
        if let type = UTType(filenameExtension: url.pathExtension), let mime = type.preferredMIMEType {
            return mime
        }
        return "application/octet-stream"
    }
}
