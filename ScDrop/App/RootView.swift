import SwiftUI

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var auth: SoundCloudAuth

    var body: some View {
        Group {
            if settings.isOnboarded && auth.isAuthenticated {
                StatusView()
            } else {
                OnboardingView()
            }
        }
    }
}
