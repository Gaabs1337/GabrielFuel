import Foundation
import UserNotifications

extension Notification.Name {
    /// Posted when the user taps the daily logging reminder (or its
    /// "Jetzt loggen" action). ContentView listens and opens the add sheet.
    static let gfOpenAddSheet = Notification.Name("gfOpenAddSheet")
}

/// UNUserNotificationCenter delegate. Two jobs:
/// - Route taps on the daily logging reminder (banner tap or the "Jetzt loggen"
///   action button) to the add sheet via an internal Notification.
/// - Show our reminders as banners even while the app is foregrounded (the
///   system default silently swallows them, which read as "reminder broken").
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let isLoggingReminder = response.notification.request.content.categoryIdentifier
            == NotificationScheduler.loggingCategoryId
        let tappedLogNow = response.actionIdentifier == NotificationScheduler.logNowActionId
            || response.actionIdentifier == UNNotificationDefaultActionIdentifier
        if response.notification.request.content.categoryIdentifier == WeeklyRecap.categoryId {
            await MainActor.run {
                NotificationCenter.default.post(name: .gfOpenStats, object: nil)
            }
            return
        }
        if isLoggingReminder && tappedLogNow {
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
