import AppKit
import UserNotifications

enum Notify {
    /// Post a system notification, best-effort (silently skipped if the user
    /// hasn't granted notification permission).
    static func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        NSSound(named: NSSound.Name("Tink"))?.play()
    }
}
