import SwiftUI
import AVKit

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var auth: SoundCloudAuth

    @State private var step: Step = .welcome
    @State private var isSigningIn = false
    @State private var authError: String?

    enum Step: Int, CaseIterable {
        case welcome, connect, defaults, done
    }

    var body: some View {
        VStack(spacing: 24) {
            ProgressDots(current: step)

            Group {
                switch step {
                case .welcome: welcome
                case .connect: connect
                case .defaults: defaults
                case .done: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
        }
        .padding(32)
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            Text("Welcome to SC Drop")
                .font(.largeTitle).bold()
            DropAnimationView()
                .frame(maxWidth: 460)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("SC Drop makes it easy to upload to SoundCloud. Just drag an audio file onto the app icon to upload directly to SoundCloud. Pin the app to your dock so you can drop from anywhere.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)
            Spacer()
            Button("Get started") { withAnimation { step = .connect } }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        }
    }

    private var connect: some View {
        VStack(spacing: 16) {
            Text("Connect SoundCloud")
                .font(.title).bold()
            Text("First, sign in to SoundCloud so your tracks are uploaded to the right place. You only have to do this once.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)

            if auth.isAuthenticated {
                Label("Connected", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .font(.title3)
            } else {
                Button {
                    Task { await runSignIn() }
                } label: {
                    if isSigningIn {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Sign in with SoundCloud")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .disabled(isSigningIn)
            }

            if let authError {
                Text(authError)
                    .foregroundStyle(.red)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            Spacer()
            HStack {
                Button("Back") { withAnimation { step = .welcome } }
                Spacer()
                Button("Next") { withAnimation { step = .defaults } }
                    .disabled(!auth.isAuthenticated)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var defaults: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Pick your defaults")
                .font(.title).bold()

            VStack(alignment: .leading, spacing: 8) {
                Text("Sharing").font(.headline)
                Picker("", selection: Binding(
                    get: { settings.sharing },
                    set: { settings.sharing = $0 }
                )) {
                    ForEach(SharingMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Private tracks are only visible to you and people you share the link with.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Track name").font(.headline)
                Picker("", selection: Binding(
                    get: { settings.nameStrategy },
                    set: { settings.nameStrategy = $0 }
                )) {
                    ForEach(NameStrategy.allCases) { strat in
                        Text(strat.label).tag(strat)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text("We'll generate a unique name (like swift-otter-4821) so you don't have to worry about filenames.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()
            HStack {
                Button("Back") { withAnimation { step = .connect } }
                Spacer()
                Button("Next") { withAnimation { step = .done } }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var done: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
            Text("You're all set")
                .font(.largeTitle).bold()
            Text("Drag any audio file onto the SC Drop icon in your dock to upload it. You can also drop files in this window. Tweak settings any time from here.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)
            Spacer()
            Button("Open SC Drop") {
                settings.isOnboarded = true
            }
            .keyboardShortcut(.defaultAction)
            .controlSize(.large)
        }
    }

    private func runSignIn() async {
        isSigningIn = true
        authError = nil
        defer { isSigningIn = false }
        do {
            try await auth.startAuthorization()
        } catch {
            authError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private struct ProgressDots: View {
    let current: OnboardingView.Step
    var body: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingView.Step.allCases, id: \.self) { step in
                Circle()
                    .fill(step.rawValue <= current.rawValue ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
            }
        }
    }
}
