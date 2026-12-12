import Foundation
import UserNotifications

/// Schedules / cancels local notifications based on current `UserSettings`.
/// Idempotent: `applyCurrentSettings(...)` always cancels our existing notifications first
/// and re-schedules from scratch. Call it whenever settings change OR on app launch.
enum NotificationScheduler {
    private static let dailyLoggingId = "GabrielFuel.dailyLogging"
    private static let sundayCheckinId = "GabrielFuel.sundayCheckin"
    static let loggingCategoryId = "GabrielFuel.category.logging"
    static let checkinCategoryId = "GabrielFuel.category.checkin"
    static let logNowActionId = "GabrielFuel.action.logNow"

    /// All identifiers we manage. Used for cancellation.
    private static let allIds: [String] = [dailyLoggingId, sundayCheckinId]

    /// Registers the "Jetzt loggen" action on the daily reminder. Call once at
    /// launch — idempotent, setNotificationCategories replaces the whole set.
    static func registerCategories() {
        let logNow = UNNotificationAction(
            identifier: logNowActionId,
            title: "Jetzt loggen",
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: loggingCategoryId,
            actions: [logNow],
            intentIdentifiers: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Cancel + reschedule based on the user's current preferences. Safe to call repeatedly.
    /// Call this on app launch and whenever notification preferences change.
    static func applyCurrentSettings(
        wantsLoggingReminder: Bool,
        loggingHour: Int?,
        wantsCheckinReminder: Bool,
        adaptiveModeEnabled: Bool
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allIds)

        // Verify permission. If denied or not-yet-determined, schedule nothing —
        // the permission prompt is handled in onboarding / settings UI.
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { return }

        if wantsLoggingReminder {
            await scheduleDailyLoggingReminder(at: loggingHour ?? 19)
        }
        if wantsCheckinReminder && adaptiveModeEnabled {
            await scheduleSundayCheckinReminder()
        }
    }

    private static func scheduleDailyLoggingReminder(at hour: Int) async {
        let content = UNMutableNotificationContent()
        content.title = "GabrielFuel"
        content.body = "Vergiss nicht, heute deine Mahlzeiten zu loggen 🍽️"
        content.sound = .default
        // "Jetzt loggen" action → NotificationResponder opens the add sheet.
        content.categoryIdentifier = loggingCategoryId

        var dateComponents = DateComponents()
        dateComponents.hour = hour
        dateComponents.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)

        let request = UNNotificationRequest(identifier: dailyLoggingId, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private static func scheduleSundayCheckinReminder() async {
        let content = UNMutableNotificationContent()
        content.title = "Wöchentlicher Check-in"
        content.body = "Schau dir die Empfehlung deines adaptiven Algorithmus für die kommende Woche an."
        content.sound = .default
        content.categoryIdentifier = checkinCategoryId

        var dateComponents = DateComponents()
        dateComponents.weekday = 1   // Sunday in iOS Calendar
        dateComponents.hour = 10
        dateComponents.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)

        let request = UNNotificationRequest(identifier: sundayCheckinId, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
}


// MARK: - Weekly recap

/// Sunday-evening push with the week in numbers. Local notifications are static,
/// so the content is rebuilt from current data every time the app goes to the
/// background (the freshest moment) and the one pending request is replaced.
enum WeeklyRecap {
    static let requestId = "GabrielFuel.weeklyRecap"
    static let categoryId = "GabrielFuel.category.weeklyRecap"
    /// Per-device switch (default on); lives in UserDefaults, not the model.
    static let enabledKey = "weeklyRecapEnabled"
    static let hour = 19

    struct Content: Equatable {
        let title: String
        let body: String
    }

    /// The recap for the week (Monday–Sunday) containing `now`, or nil when
    /// nothing was logged yet — an empty recap would only nag.
    static func make(
        entries: [LogEntry],
        weighings: [WeightEntry],
        goal: Double,
        useKJ: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Content? {
        var cal = calendar
        cal.firstWeekday = 2
        guard let week = cal.dateInterval(of: .weekOfYear, for: now) else { return nil }
        let perDay = Dictionary(grouping: entries.filter { week.contains($0.date) }) {
            cal.startOfDay(for: $0.date)
        }.mapValues { $0.reduce(0) { $0 + $1.calories } }
        guard !perDay.isEmpty else { return nil }

        let logged = perDay.count
        let hits = perDay.values.filter { DayGoalWindow.contains(kcal: $0, goal: goal) }.count
        let average = perDay.values.reduce(0, +) / Double(logged)

        var parts = ["\(logged)/7 Tage geloggt"]
        if goal > 0 { parts.append("\(hits) im Ziel") }
        let formattedAverage = NutritionCalculator.formatGroupedCalories(average, useKJ: useKJ)
        parts.append("Ø \(formattedAverage)")
        if let rate = TrendWeightCalculator.robustRate(weighings: weighings, endingAt: now) {
            parts.append(String(format: "Trend %@%.1f kg/Woche", rate.kgPerWeek > 0 ? "+" : "", rate.kgPerWeek))
        }

        let title: String
        switch hits {
        case 5...: title = "Starke Woche 💪"
        case 3...4: title = "Solide Woche 👍"
        default: title = logged >= 5 ? "Dranbleiben zahlt sich aus 🔥" : "Dein Wochenrückblick"
        }
        return Content(title: title, body: parts.joined(separator: " · ") + "\nTippe für deine Wochenringe.")
    }

    /// Replaces the pending recap with fresh content for this Sunday 19:00
    /// (or removes it when disabled, not authorised, or there is nothing to say).
    static func reschedule(content: Content?, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestId])
        let enabled = UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
        guard enabled, let content else { return }
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        var cal = Calendar.current
        cal.firstWeekday = 2
        guard let week = cal.dateInterval(of: .weekOfYear, for: now),
              let sunday = cal.date(byAdding: .day, value: 6, to: week.start),
              let fireDate = cal.date(bySettingHour: hour, minute: 0, second: 0, of: sunday),
              fireDate > now else { return }

        let note = UNMutableNotificationContent()
        note.title = content.title
        note.body = content.body
        note.sound = .default
        note.categoryIdentifier = categoryId
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate),
            repeats: false
        )
        try? await center.add(UNNotificationRequest(identifier: requestId, content: note, trigger: trigger))
    }
}

extension Notification.Name {
    /// Posted when the weekly recap push is tapped: ContentView opens Stats.
    static let gfOpenStats = Notification.Name("gfOpenStats")
}
