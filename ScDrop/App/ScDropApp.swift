import SwiftUI

@main
struct ScDropApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var settings = AppSettings.shared
    @StateObject private var auth = SoundCloudAuth.shared
    @StateObject private var coordinator = UploadCoordinator.shared

    var body: some Scene {
        WindowGroup("SC Drop") {
            RootView()
                .environmentObject(settings)
                .environmentObject(auth)
                .environmentObject(coordinator)
                .frame(width: 560, height: 540)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
