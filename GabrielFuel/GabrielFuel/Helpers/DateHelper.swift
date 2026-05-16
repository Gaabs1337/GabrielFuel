import Foundation

/// Centralised date utilities. All formatting uses the `de_DE` locale to match the app's German UI.
enum DateHelper {
    static func startOfDay(_ date: Date) -> Date {
        Calendar.current.startOfDay(for: date)
    }

    static func isSameDay(_ a: Date, _ b: Date) -> Bool {
        Calendar.current.isDate(a, inSameDayAs: b)
    }

    /// Long format used in the HomeView navigation bar, e.g. "Samstag, 28. März".
    static func formatted(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "EEEE, d. MMMM"
        return formatter.string(from: date)
    }

    /// Short format used in chart annotations and delta labels, e.g. "28. Mär".
    static func shortFormatted(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "d. MMM"
        return formatter.string(from: date)
    }

    static func addDays(_ days: Int, to date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func daysBetween(_ start: Date, _ end: Date) -> Int {
        Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0
    }

    /// Returns the most recent Sunday at start-of-day. Used to anchor weekly check-ins so the
    /// persisted `WeeklyCheckin.date` matches what `HomeView.shouldShowCheckinCard` looks for —
    /// otherwise accepting on Mon/Tue/etc. would store today's date and never hide the card.
    static func mostRecentSundayStart(_ now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        var d = today
        // Calendar.weekday: 1 = Sunday
        while calendar.component(.weekday, from: d) != 1 {
            guard let prev = calendar.date(byAdding: .day, value: -1, to: d) else { break }
            d = prev
        }
        return d
    }

    /// Returns every calendar day between `start` and `end` inclusive, normalised to start-of-day.
    /// Used by StatsViewModel to generate the X-axis for charts even on days with no logs.
    static func datesInRange(from start: Date, to end: Date) -> [Date] {
        var dates: [Date] = []
        var current = startOfDay(start)
        let endDay = startOfDay(end)
        while current <= endDay {
            dates.append(current)
            current = addDays(1, to: current)
        }
        return dates
    }
}
