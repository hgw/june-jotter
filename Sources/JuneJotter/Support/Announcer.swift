import AppKit
import UserNotifications

/// 状態の変化を VoiceOver と通知で伝える
@MainActor
enum Announcer {
    static func post(_ message: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    static func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    /// 通知センターにも出す。アプリが手前にないときに結果を知らせるため
    static func notify(_ title: String, body: String = "") {
        post(body.isEmpty ? title : "\(title)。\(body)")
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
