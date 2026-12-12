import Foundation
import SwiftData

/// Segmented control options for the stats time range picker.
///
/// `.custom` is kept in the enum (existing UserSettings rows may reference it)
/// but is no longer shown in the picker UI — see `TimeRangePickerView`.
enum TimeRange: String, CaseIterable {
    case week = "7T"
    case month = "30T"
    case quarter = "90T"
    case year = "1J"
    case custom = "Eigener"

    /// Segments the UI exposes — drops `.custom` so the picker stays clean. New
    /// 1-year filter sits at the end so the existing 7/30/90 order is preserved.
    static var pickerCases: [TimeRange] { [.week, .month, .quarter, .year] }

    /// Inclusive calendar-day count represented by the label. A start offset
    /// of `-7` plus today produced eight days for the old "7T" range.
    var calendarDayCount: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .year: return 365
        case .custom: return nil
        }
    }
}

/// Aggregated nutrition totals for a single calendar day — used as the data point type for all charts.
struct DailyStats {
    let date: Date
    let calories: Double
    let protein: Double
    let carbs: Double
    let fat: Double
}

/// Drives the StatsView. Owns the time range selection and exposes computed analytics
/// (moving averages, streaks, weekday patterns, consistency score).
@Observable
class StatsViewModel {
    // Audit fix I-5: cache the weekday-label formatter so it isn't rebuilt every
    // time the bento weekday chart re-renders.
    private static let weekdayShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEE"
        return f
    }()

    var timeRange: TimeRange = .week
    var customStart: Date = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    var customEnd: Date = Date()

    var startDate: Date {
        guard let days = timeRange.calendarDayCount else { return customStart }
        return DateHelper.addDays(-(days - 1), to: Date())
    }

    var endDate: Date { timeRange == .custom ? customEnd : Date() }

    /// Builds a `DailyStats` for every day in the selected range, including days with zero entries
    /// (calories = 0) so charts always have a continuous X-axis.
    func dailyStats(from entries: [LogEntry]) -> [DailyStats] {
        let cal = Calendar.current
        let dates = DateHelper.datesInRange(from: startDate, to: endDate)
        let grouped = Dictionary(grouping: entries) { cal.startOfDay(for: $0.date) }
        return dates.map { date in
            let dayEntries = grouped[cal.startOfDay(for: date)] ?? []
            return DailyStats(
                date: date,
                calories: NutritionCalculator.totalCalories(from: dayEntries),
                protein: NutritionCalculator.totalProtein(from: dayEntries),
                carbs: NutritionCalculator.totalCarbs(from: dayEntries),
                fat: NutritionCalculator.totalFat(from: dayEntries)
            )
        }
    }

    /// Average kcal/day over days that actually have entries (skips zero-calorie days).
    func averageCalories(stats: [DailyStats]) -> Double {
        let logged = stats.filter { $0.calories > 0 }
        guard !logged.isEmpty else { return 0 }
        return logged.reduce(0) { $0 + $1.calories } / Double(logged.count)
    }

    /// Trailing moving average with the given window size. For window=7 this smooths out
    /// weekly fluctuations in the macro trend chart.
    func movingAverage(values: [Double], window: Int = 7) -> [Double] {
        values.enumerated().map { i, _ in
            let start = max(0, i - window + 1)
            let slice = values[start...i]
            return slice.reduce(0, +) / Double(slice.count)
        }
    }

    /// Counts consecutive days ending today (or yesterday if today has no logs yet)
    /// that have at least one log entry, matching Home's logging streak.
    func streak(entries: [LogEntry]) -> Int {
        let cal = Calendar.current
        let loggedDays = Set(entries.map { cal.startOfDay(for: $0.date) })
        var date = cal.startOfDay(for: Date())
        if !loggedDays.contains(date) {
            date = DateHelper.addDays(-1, to: date)
        }
        var count = 0
        while loggedDays.contains(date) {
            count += 1
            date = DateHelper.addDays(-1, to: date)
        }
        return count
    }

    /// Average kcal per weekday over the filtered entry set.
    /// Returns Mon…Sun order (weekday component: Mon=2…Sat=7, Sun=1).
    ///
    /// Audit fix I-2: aggregates kcal PER DAY first, then averages those daily totals per
    /// weekday. The prior implementation averaged individual `LogEntry.calories` values —
    /// a Monday with 5x400-kcal entries reported avg=400 instead of 2000, scaling the bento
    /// bars to entry sizes instead of daily totals.
    func weekdayAverages(entries: [LogEntry]) -> [(String, Double)] {
        let averagesByWeekday = Self.weekdayAverages(from: entries)
        // German week starts on Monday: 2, 3, 4, 5, 6, 7, 1 (Sun last)
        let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
        return weekdayOrder.map { wd in
            let refDate = Calendar.current.date(from: DateComponents(weekday: wd)) ?? Date()
            let label = Self.weekdayShortFormatter.string(from: refDate)
            return (label, averagesByWeekday[wd] ?? 0)
        }
    }

    /// Testable pure helper: returns a dictionary keyed by weekday component (1=Sun, 2=Mon, ...)
    /// of the mean daily kcal total observed for that weekday. Days with no entries are simply
    /// absent from the result (no zero-padding); the caller can default-coalesce as needed.
    static func weekdayAverages(
        from entries: [LogEntry],
        calendar: Calendar = .current
    ) -> [Int: Double] {
        // Step 1: sum kcal per calendar day.
        var perDayTotals: [Date: Double] = [:]
        for entry in entries {
            let day = calendar.startOfDay(for: entry.date)
            perDayTotals[day, default: 0] += entry.calories
        }
        // Step 2: bucket daily totals by weekday and average.
        var perWeekday: [Int: [Double]] = [:]
        for (day, total) in perDayTotals {
            let weekday = calendar.component(.weekday, from: day)
            perWeekday[weekday, default: []].append(total)
        }
        return perWeekday.mapValues { values in
            values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
        }
    }

    /// Percentage of logged days where calories landed within ±10% of the daily goal.
    func consistencyScore(stats: [DailyStats], goal: Double) -> Double {
        guard !stats.isEmpty, goal > 0 else { return 0 }
        let logged = stats.filter { $0.calories > 0 }
        guard !logged.isEmpty else { return 0 }
        let inRange = logged.filter { abs($0.calories - goal) / goal <= 0.1 }
        return Double(inRange.count) / Double(logged.count) * 100
    }
}
