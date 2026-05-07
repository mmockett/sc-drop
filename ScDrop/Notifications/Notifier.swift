import Foundation
import UserNotifications
import AppKit

/// Thin wrapper around `UNUserNotificationCenter` for upload lifecycle toasts.
/// On a successful upload, clicking the notification opens the track URL.
@MainActor
final class Notifier: NSObject, ObservableObject {
    static let shared = Notifier()

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorizationIfNeeded() async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func notifyStart(filename: String) {
        post(
            id: "start-\(UUID().uuidString)",
            title: "Uploading to SoundCloud",
            body: filename,
            url: nil
        )
    }

    func notifySuccess(title: String, trackURL: String?) {
        post(
            id: "ok-\(UUID().uuidString)",
            title: "Uploaded \(title)",
            body: trackURL ?? "Tap to open SoundCloud.",
            url: trackURL
        )
    }

    func notifyFailure(filename: String, message: String) {
        post(
            id: "err-\(UUID().uuidString)",
            title: "Upload failed: \(filename)",
            body: message,
            url: nil
        )
    }

    private func post(id: String, title: String, body: String, url: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil
        if let url {
            content.userInfo = ["openURL": url]
        }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        center.add(request, withCompletionHandler: nil)
    }
}

extension Notifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let urlString = response.notification.request.content.userInfo["openURL"] as? String,
           let url = URL(string: urlString) {
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        }
        completionHandler()
    }
}
