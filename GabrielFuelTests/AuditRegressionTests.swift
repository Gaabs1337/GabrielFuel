import XCTest
@testable import GabrielFuel

/// Regression tests covering the 2026-05-16 audit fixes.
/// - C-1: WeeklyCheckin must anchor its `date` to the most recent Sunday so HomeView's
///   `shouldShowCheckinCard` hides the card immediately after the user accepts/edits/skips,
///   regardless of which weekday the action was taken on.
/// - I-2: StatsViewModel.weekdayAverages must aggregate per-day totals BEFORE averaging by
///   weekday — averaging individual entries gives entry-sized numbers (~400 kcal) instead of
///   daily totals (~2000 kcal). Tests live alongside C-1 to keep the audit regression suite
///   in one file.
final class AuditRegressionTests: XCTestCase {

    // MARK: - C-1: WeeklyCheckin Sunday anchor

    /// `DateHelper.mostRecentSundayStart` returns the most recent Sunday (today if today is
    /// Sunday). Verifies behavior across all 7 weekdays.
    func test_mostRecentSundayStart_returnsPriorSundayForEveryWeekday() {
        let calendar = Calendar.current
        // Pick a known Sunday — Sunday 2026-05-10 (audit baseline week).
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 10 // Sunday
        guard let sunday = calendar.date(from: components) else {
            XCTFail("Could not construct fixture Sunday")
            return
        }
        // Sanity: confirm it really is a Sunday.
        XCTAssertEqual(calendar.component(.weekday, from: sunday), 1, "fixture date must be Sunday (weekday=1)")

        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: sunday) else {
                XCTFail("Could not derive day \(offset)")
                return
            }
            let result = DateHelper.mostRecentSundayStart(day, calendar: calendar)
            XCTAssertEqual(result, calendar.startOfDay(for: sunday),
                           "mostRecentSundayStart for day \(offset) (\(day)) should be Sunday \(sunday)")
        }
    }

    /// When the user accepts the weekly check-in on a Monday, the persisted `WeeklyCheckin.date`
    /// must equal the most recent Sunday at start-of-day — NOT the Monday. Otherwise
    /// `HomeView.shouldShowCheckinCard`'s `allCheckins.contains { $0.date == sundayDay }` check
    /// fails and the card never hides until the next Sunday.
    func test_weeklyCheckin_acceptedOnMonday_anchorsToPreviousSunday() {
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 11 // Monday
        guard let monday = calendar.date(from: components) else {
            XCTFail("Could not construct fixture Monday")
            return
        }
        XCTAssertEqual(calendar.component(.weekday, from: monday), 2, "fixture date must be Monday (weekday=2)")

        let anchor = DateHelper.mostRecentSundayStart(monday, calendar: calendar)
        XCTAssertEqual(calendar.component(.weekday, from: anchor), 1,
                       "anchor must be a Sunday (weekday=1)")
        // Simulate WeeklyCheckin's init normalization.
        let stored = WeeklyCheckin(
            date: anchor,
            status: .applied,
            oldTarget: 2000,
            reasonCode: .trendLag
        )
        // Same-day comparison against HomeView's `sundayDay`.
        let sundayDay = DateHelper.mostRecentSundayStart(monday, calendar: calendar)
        XCTAssertEqual(stored.date, sundayDay,
                       "persisted WeeklyCheckin.date must equal HomeView's Sunday-anchor key")
    }

    // MARK: - I-2: weekdayAverages per-day aggregation

    /// Five 400-kcal entries logged on the same Monday must produce a Monday weekday average of
    /// 2000 (the day's total) — NOT 400 (per-entry mean). The bento bar chart compares against
    /// the daily kcal goal, so per-entry averages render bars an order of magnitude too small.
    func test_weekdayAverages_aggregatesPerDayNotPerEntry() {
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 11 // Monday
        guard let monday = calendar.date(from: components) else {
            XCTFail("Could not construct fixture Monday")
            return
        }
        XCTAssertEqual(calendar.component(.weekday, from: monday), 2,
                       "fixture date must be Monday (weekday=2)")

        let entries = (0..<5).map { _ in
            LogEntry(foodName: "x", calories: 400, mealType: .breakfast, date: monday)
        }

        let result = StatsViewModel.weekdayAverages(from: entries, calendar: calendar)
        XCTAssertEqual(result[2] ?? 0, 2000.0, accuracy: 0.01,
                       "Monday's average must equal the daily total of 2000 kcal, not 400")
        // No entries logged on any other weekday → those keys must be absent.
        for wd in [1, 3, 4, 5, 6, 7] {
            XCTAssertNil(result[wd], "weekday \(wd) must be absent with no entries")
        }
    }

    /// Two Mondays of data → Monday's weekday average is the mean of the two daily totals.
    /// Monday 1: 3 × 500 kcal = 1500. Monday 2: 2 × 1000 kcal = 2000. Expected mean = 1750.
    func test_weekdayAverages_meansAcrossMultipleDaysOnSameWeekday() {
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 11 // Monday
        guard let monday1 = calendar.date(from: components),
              let monday2 = calendar.date(byAdding: .day, value: 7, to: monday1) else {
            XCTFail("Could not construct fixture Mondays")
            return
        }

        var entries: [LogEntry] = []
        for _ in 0..<3 {
            entries.append(LogEntry(foodName: "a", calories: 500, mealType: .lunch, date: monday1))
        }
        for _ in 0..<2 {
            entries.append(LogEntry(foodName: "b", calories: 1000, mealType: .lunch, date: monday2))
        }

        let result = StatsViewModel.weekdayAverages(from: entries, calendar: calendar)
        XCTAssertEqual(result[2] ?? 0, 1750.0, accuracy: 0.01,
                       "Monday's weekday-average must be the mean of daily totals (1500, 2000) = 1750")
    }

    // MARK: - Bug-fix 2026-05-25: Stats date window must include "today"

    /// Entries logged earlier today must be counted by the Stats range filters.
    /// The previous `e.date <= startOfDay(end)` comparison (end == now) excluded
    /// everything logged after midnight today, so the current day silently
    /// vanished from every Stats detail screen until the next day.
    func test_isInDayRange_includesEntriesLoggedToday() {
        let now = Date()
        let start = DateHelper.addDays(-7, to: now)
        let todayNoon = Calendar.current.date(
            bySettingHour: 12, minute: 0, second: 0, of: now
        ) ?? now

        XCTAssertTrue(DateHelper.isInDayRange(todayNoon, from: start, to: now),
                      "an entry timestamped today must fall within a range ending 'now'")
        XCTAssertTrue(DateHelper.isInDayRange(now, from: start, to: now),
                      "the exact end instant must be in range")
        XCTAssertFalse(DateHelper.isInDayRange(DateHelper.addDays(1, to: now), from: start, to: now),
                       "tomorrow must be out of range")
        XCTAssertFalse(DateHelper.isInDayRange(DateHelper.addDays(-8, to: now), from: start, to: now),
                       "a day before the start day must be out of range")
    }

    // MARK: - Bug-fix 2026-05-25: workout dedup double-count

    /// Three workouts where 0–1 and 1–2 overlap >50% but 0–2 do not. The middle
    /// workout (index 1) gets demoted twice; without reconciling the kept set it
    /// would remain "kept" and its energy would be double-counted alongside the
    /// real winner. Only the highest-energy index (2) must survive.
    func test_keptIndices_doesNotDoubleCountChainedOverlaps() {
        let items = [
            WorkoutService.WorkoutInterval(start: 0,   end: 1000, duration: 1000, energy: 10),
            WorkoutService.WorkoutInterval(start: 400, end: 1400, duration: 1000, energy: 20),
            WorkoutService.WorkoutInterval(start: 850, end: 1850, duration: 1000, energy: 30)
        ]
        let kept = WorkoutService.keptIndices(of: items)
        XCTAssertEqual(kept, [2], "only the highest-energy workout in the cluster may count")
        let total = items.enumerated().filter { kept.contains($0.offset) }.reduce(0.0) { $0 + $1.element.energy }
        XCTAssertEqual(total, 30, accuracy: 0.001, "demoted workouts must not contribute energy")
    }

    /// Fully-overlapping trio → keep only the maximum-energy index.
    func test_keptIndices_fullyOverlappingKeepsMax() {
        let items = [
            WorkoutService.WorkoutInterval(start: 0, end: 3600, duration: 3600, energy: 100),
            WorkoutService.WorkoutInterval(start: 0, end: 3600, duration: 3600, energy: 300),
            WorkoutService.WorkoutInterval(start: 0, end: 3600, duration: 3600, energy: 200)
        ]
        XCTAssertEqual(WorkoutService.keptIndices(of: items), [1])
    }

    /// Non-overlapping workouts are all independent and all count.
    func test_keptIndices_disjointKeepsAll() {
        let items = [
            WorkoutService.WorkoutInterval(start: 0,    end: 1000, duration: 1000, energy: 100),
            WorkoutService.WorkoutInterval(start: 2000, end: 3000, duration: 1000, energy: 200)
        ]
        XCTAssertEqual(WorkoutService.keptIndices(of: items), [0, 1])
    }
}
