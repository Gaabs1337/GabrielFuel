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
