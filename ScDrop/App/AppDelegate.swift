import AppKit

/// AppKit bridge for events SwiftUI doesn't surface: dock-icon file drops and
/// the "open files" Apple Event. Each file URL is handed off to
/// `UploadCoordinator`. AppKit invokes these methods on the main thread, so
/// the whole class is `@MainActor`.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        SoundCloudAuth.shared.bootstrap()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let fileURLs = urls.filter { $0.isFileURL }
        guard !fileURLs.isEmpty else { return }
        UploadCoordinator.shared.enqueue(fileURLs)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
