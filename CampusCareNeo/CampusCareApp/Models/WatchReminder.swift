import Foundation
import UserNotifications

@MainActor
enum WatchReminder {
    private static let id = "watch.primary.stale"
    static func update(_ plan: WatchPlan) {
        let center = UNUserNotificationCenter.current()
        let defaults = UserDefaults.standard
        let scheduledKey = "watchAlertDeadline"
        let previous = defaults.object(forKey: scheduledKey) as? Date
        func cancel() {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
            defaults.removeObject(forKey: scheduledKey)
        }
        guard defaults.bool(forKey: "watchAlerts"), let main = plan.primary, plan.reminderHours > 0
        else { cancel(); return }
        let now = Date()
        let last = max(plan.last(main) ?? .distantPast, plan.changedAt ?? .distantPast)
        let interval = Double(plan.reminderHours)*3600
        let when = max(last.addingTimeInterval(interval), plan.snoozedUntil ?? .distantPast)
        guard plan.needsSwitch(at: max(now, when)) else { cancel(); return }
        // Do not replace a pending request or re-send it when the same outage continues.
        guard previous != when else { return }
        cancel()
        defaults.set(when, forKey: scheduledKey)
        let content = UNMutableNotificationContent()
        content.title = "是否更换主表？"
        content.body = "\(main.title) 长时间没有新记录。打开 CampusCare 选择是否改用 \(main.other.title)。"
        content.sound = .default
        if when <= now {
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        } else {
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: when.timeIntervalSince(now), repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
