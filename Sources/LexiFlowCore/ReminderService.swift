import Foundation
import UserNotifications

/// 本地每日复习提醒（系统通知，不依赖网络/账号）。
@MainActor
public final class ReminderService {
    private let center = UNUserNotificationCenter.current()
    private let identifier = "lexiflow.daily.review"

    public init() {}

    public func scheduleDailyReminder(enabled: Bool, dueCount: Int, hour: Int = 20, minute: Int = 0) async -> Bool {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard enabled else { return true }
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return false }
        case .denied:
            return false
        default:
            break
        }
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let content = UNMutableNotificationContent()
        content.title = "LexiFlow 今日复习"
        if dueCount > 0 {
            content.body = "有 \(dueCount) 个单词等待复习，现在开始吧。"
        } else {
            content.body = "今天的单词都复习完了，也可以回顾最近收藏的语境。"
        }
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    public func cancelDailyReminder() {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
