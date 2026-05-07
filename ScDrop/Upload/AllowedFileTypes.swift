import Foundation
import UniformTypeIdentifiers

/// Single source of truth for which audio/container files SC Drop will accept.
/// SoundCloud's documented supported formats:
/// WAV, FLAC, AIFF, ALAC, MP3, AAC, Ogg/Vorbis, MP4, MP2, M4A, 3GP, 3G2, MJ2, WMA, AMR.
enum AllowedFileTypes {
    /// Lowercase file extensions we accept. Matched against `URL.pathExtension`.
    /// Multiple entries per format account for common variants (e.g. `aiff` vs `aif`).
    static let extensions: Set<String> = [
        "wav", "wave",
        "flac",
        "aif", "aiff", "aifc",
        "alac",
        "mp3",
        "aac", "adts",
        "ogg", "oga",
        "mp4",
        "mp2",
        "m4a",
        "3gp", "3gpp",
        "3g2", "3gpp2",
        "mj2",
        "wma",
        "amr"
    ]

    /// Human-readable summary used in onboarding / drop-zone hints.
    static let displaySummary = "WAV, FLAC, AIFF, ALAC, MP3, AAC, OGG, MP4, MP2, M4A, 3GP, 3G2, MJ2, WMA, AMR"

    static func isAllowed(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }
}
