import AppKit
import Domain
import Observation
import UserNotifications

/// Shows Session notifications through macOS and reports which one was clicked.
@MainActor
@Observable
final class SessionNotifier: NSObject, SessionNotifying {
    /// The item whose notification was clicked. The root view opens it and resets this.
    var clicked: WorkItemID?

    @ObservationIgnored private var askedForPermission = false

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    var isAppActive: Bool { NSApp.isActive }

    func requestPermission() {
        guard !askedForPermission else { return }
        askedForPermission = true
        // Whatever the answer is, macOS then shows or drops the notifications. Nothing else depends on it.
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    func notify(_ item: WorkItemID, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["repository": item.repository, "number": item.number]
        let request = UNNotificationRequest(identifier: identifier(item), content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    func withdraw(_ item: WorkItemID) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier(item)])
    }

    private func identifier(_ item: WorkItemID) -> String { "session \(item.repository.lowercased()) \(item.number)" }
}

extension SessionNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let repository = info["repository"] as? String, let number = info["number"] as? Int else { return }
        await MainActor.run {
            NSApp.activate()
            NSApp.windows.first { $0.isMiniaturized }?.deminiaturize(nil)
            clicked = WorkItemID(repository: repository, number: number)
        }
    }
}
