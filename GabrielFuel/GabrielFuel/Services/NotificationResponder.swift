import Foundation
import UserNotifications

extension Notification.Name {
    /// Posted when the user taps the daily logging reminder (or its
    /// "Jetzt loggen" action). ContentView listens and opens the add sheet.
    static let gfOpenAddSheet = Notification.Name("gfOpenAddSheet")
    /// Posted when the user taps the Sunday adaptive check-in reminder.
    static let gfOpenHome = Notification.Name("gfOpenHome")
    /// Posted when settings change and the weekly recap push should be rebuilt.
    static let gfRefreshWeeklyRecap = Notification.Name("gfRefreshWeeklyRecap")
}

/// UNUserNotificationCenter delegate. Two jobs:
/// - Route taps on reminders (daily logging, weekly recap, Sunday check-in) to
///   ContentView, persisting a cold-launch pending flag so terminated launches
///   never drop the action before SwiftUI mounts `.onReceive`.
/// - Show our reminders as banners even while the app is foregrounded (the
///   system default silently swallows them, which read as "reminder broken").
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    static let pendingOpenStatsKey = "gfPendingOpenStats"
    static let pendingOpenHomeKey = "gfPendingOpenHome"

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let category = response.notification.request.content.categoryIdentifier
        if category == WeeklyRecap.categoryId {
            UserDefaults.standard.set(true, forKey: Self.pendingOpenStatsKey)
            await MainActor.run {
                NotificationCenter.default.post(name: .gfOpenStats, object: nil)
            }
            return
        }
        if category == NotificationScheduler.checkinCategoryId {
            UserDefaults.standard.set(true, forKey: Self.pendingOpenHomeKey)
            await MainActor.run {
                NotificationCenter.default.post(name: .gfOpenHome, object: nil)
            }
            return
        }
        let isLoggingReminder = category == NotificationScheduler.loggingCategoryId
        let tappedLogNow = response.actionIdentifier == NotificationScheduler.logNowActionId
            || response.actionIdentifier == UNNotificationDefaultActionIdentifier
        if isLoggingReminder && tappedLogNow {
            UserDefaults.standard.set(true, forKey: LogFoodShortcut.pendingKey)
            await MainActor.run {
                NotificationCenter.default.post(name: .gfOpenAddSheet, object: nil)
            }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
