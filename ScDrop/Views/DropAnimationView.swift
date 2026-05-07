import SwiftUI
import AVKit
import AppKit

/// Plays the bundled `DropAnimation.mov` as a silent, looping, controls-free
/// illustration on the welcome screen. Falls back to a static glyph if the
/// resource cannot be found (e.g. during previews).
///
/// The view enforces the video's native 770:454 aspect ratio so the player
/// fills its frame without letterbox bars.
struct DropAnimationView: View {
    static let aspectRatio: CGFloat = 770.0 / 454.0

    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "DropAnimation", withExtension: "mov") {
                LoopingVideo(url: url)
            } else {
                placeholder
            }
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
        }
    }
}

private struct LoopingVideo: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        let container = NSView(frame: .zero)
        container.wantsLayer = true

        // AVPlayerLooper + AVQueuePlayer is Apple's recommended way to loop a
        // single asset. It handles the wrap-around seamlessly and starts from
        // the beginning of the asset's playable range, sidestepping any
        // non-zero current/poster time that a QuickTime-trimmed `.mov` might
        // carry over.
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let player = AVQueuePlayer()
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.automaticallyWaitsToMinimizeStalling = false
        let looper = AVPlayerLooper(player: player, templateItem: item)
        context.coordinator.player = player
        context.coordinator.looper = looper

        let playerView = AVPlayerView()
        playerView.player = player
        playerView.controlsStyle = .none
        playerView.videoGravity = .resizeAspect
        playerView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(playerView)
        NSLayoutConstraint.activate([
            playerView.topAnchor.constraint(equalTo: container.topAnchor),
            playerView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            playerView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])

        player.play()
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) { }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        // Both must be retained for looping to continue. AVPlayerLooper holds
        // weak references internally; if it deallocates the loop stops.
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
    }
}
