import Foundation
import SwiftUI

enum SharingMode: String, CaseIterable, Identifiable, Codable {
    case `private`
    case `public`

    var id: String { rawValue }

    var label: String {
        switch self {
        case .private: return "Private"
        case .public: return "Public"
        }
    }

    var apiValue: String {
        switch self {
        case .private: return "private"
        case .public: return "public"
        }
    }
}

enum NameStrategy: String, CaseIterable, Identifiable, Codable {
    case filename
    case random

    var id: String { rawValue }

    var label: String {
        switch self {
        case .filename: return "Use file name"
        case .random: return "Generate a random name"
        }
    }
}

/// User-visible app preferences. Backed by `UserDefaults` via `@AppStorage`,
/// so views can observe these directly. Token state is intentionally stored
/// elsewhere (in the Keychain) and not on this object.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Keys {
        static let isOnboarded = "isOnboarded"
        static let sharing = "sharing"
        static let nameStrategy = "nameStrategy"
    }

    @AppStorage(Keys.isOnboarded) var isOnboarded: Bool = false
    @AppStorage(Keys.sharing) var sharingRaw: String = SharingMode.private.rawValue
    @AppStorage(Keys.nameStrategy) var nameStrategyRaw: String = NameStrategy.random.rawValue

    var sharing: SharingMode {
        get { SharingMode(rawValue: sharingRaw) ?? .private }
        set { sharingRaw = newValue.rawValue }
    }

    var nameStrategy: NameStrategy {
        get { NameStrategy(rawValue: nameStrategyRaw) ?? .random }
        set { nameStrategyRaw = newValue.rawValue }
    }
}
