import XCTest
@testable import GabrielFuel

final class TrendWeightCalculatorTests: XCTestCase {
    func test_returns_empty_with_fewer_than_5_weighings() {
        let weighings = (1...4).map {
            WeightEntry(weight: 80, date: Self.dateFor(daysAgo: 5 - $0))
        }
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertTrue(trend.isEmpty)
    }

    func test_initial_trend_equals_mean_of_first_5_weighings() {
        // 5 weighings: 80, 80.5, 79.5, 80.2, 80.3 → mean = 80.1
        let values = [80.0, 80.5, 79.5, 80.2, 80.3]
        let weighings = values.enumerated().map { (idx, v) in
            WeightEntry(weight: v, date: Self.dateFor(daysAgo: 5 - idx))
        }
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.count, 1, "Bootstrap produces one anchored trend point")
        XCTAssertEqual(trend.first!.trend, 80.1, accuracy: 0.01)
    }

    func test_alpha_for_daily_weighing_is_0_10() {
        // 6 weighings, all consecutive days — sixth weighing applies α=0.1
        // Initial trend after 5 = 80.0
        // 6th weighing = 81.0 (1 day gap), α = 1 − 0.9^1 = 0.1
        // new_trend = 0.1 * 81 + 0.9 * 80 = 8.1 + 72 = 80.1
        let weighings = (0...5).map { i in
            WeightEntry(weight: i == 5 ? 81.0 : 80.0, date: Self.dateFor(daysAgo: 5 - i))
        }
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.count, 2)
        XCTAssertEqual(trend.last!.trend, 80.1, accuracy: 0.001)
    }

    func test_alpha_for_3_day_gap_is_0_27() {
        // First 5 weighings produce trend = 80.0 (anchored at day 0)
        // 6th weighing at day +3, weight 82.0
        // α = 1 − 0.9^3 = 1 − 0.729 = 0.271
        // new_trend = 0.271 * 82 + 0.729 * 80 = 22.222 + 58.32 = 80.542
        var weighings = (0..<5).map { i in
            WeightEntry(weight: 80.0, date: Self.dateFor(daysAgo: 10 - i))
        }
        weighings.append(WeightEntry(weight: 82.0, date: Self.dateFor(daysAgo: 3)))
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.last!.trend, 80.542, accuracy: 0.01)
    }

    func test_alpha_for_7_day_gap_is_0_52() {
        // After 5 weighings at trend=80, then 7-day gap with weight 84
        // α = 1 − 0.9^7 = 1 − 0.4783 = 0.5217
        // new_trend = 0.5217 * 84 + 0.4783 * 80 = 43.82 + 38.27 = 82.09
        var weighings: [WeightEntry] = (0..<5).map { idx in
            WeightEntry(weight: 80.0, date: Self.dateFor(daysAgo: 14 - idx))
        }
        weighings.append(WeightEntry(weight: 84.0, date: Self.dateFor(daysAgo: 3)))
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.last!.trend, 82.09, accuracy: 0.05)
    }

    func test_unsorted_weighings_are_sorted_by_date() {
        // Same data as test_alpha_for_daily_weighing but in reverse order
        var weighings = (0...5).map { i in
            WeightEntry(weight: i == 5 ? 81.0 : 80.0, date: Self.dateFor(daysAgo: 5 - i))
        }
        weighings.reverse()
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.last!.trend, 80.1, accuracy: 0.001)
    }

    func test_trendValue_interpolates_exact_14_day_cutoff() throws {
        let latest = Self.dateFor(daysAgo: 0)
        let points = [
            TrendWeightCalculator.TrendPoint(date: Self.dateFor(daysAgo: 16), trend: 82.0),
            TrendWeightCalculator.TrendPoint(date: Self.dateFor(daysAgo: 12), trend: 81.0),
            TrendWeightCalculator.TrendPoint(date: latest, trend: 80.0)
        ]
        let past = try XCTUnwrap(TrendWeightCalculator.trendValue(daysAgo: 14, in: points))
        let change = try XCTUnwrap(TrendWeightCalculator.trendChange(overDays: 14, in: points))
        XCTAssertEqual(past, 81.5, accuracy: 0.001)
        XCTAssertEqual(change, -1.5, accuracy: 0.001)
    }

    func test_trendValue_requires_full_history() {
        let points = [
            TrendWeightCalculator.TrendPoint(date: Self.dateFor(daysAgo: 10), trend: 81),
            TrendWeightCalculator.TrendPoint(date: Self.dateFor(daysAgo: 0), trend: 80)
        ]
        XCTAssertNil(TrendWeightCalculator.trendValue(daysAgo: 14, in: points))
    }

    private static func dateFor(daysAgo: Int) -> Date {
        Calendar.current.startOfDay(for: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)))
    }
}

// MARK: - Robust measured rate

final class RobustRateTests: XCTestCase {
    private func day(_ daysAgo: Int, hour: Int = 7) -> Date {
        Calendar.current.date(byAdding: .hour, value: hour, to: TestDates.dateFor(daysAgo: daysAgo))!
    }

    /// Two weeks into a new 0.5 kg/week cut the EWMA reads ~0.25; the measured
    /// rate must see the real pace.
    func test_rate_has_no_lag_after_a_new_cut_starts() {
        var weighings: [WeightEntry] = (15...44).map { WeightEntry(weight: 80, date: day($0)) }
        weighings += (0...14).map { ago in
            WeightEntry(weight: 80 - 0.5 / 7 * Double(15 - ago), date: day(ago))
        }
        let rate = TrendWeightCalculator.robustRate(weighings: weighings, endingAt: Date())
        XCTAssertNotNil(rate)
        // 21-day window still holds 6 flat days, so it is not exactly -0.5,
        // but far closer than the EWMA's -0.25.
        XCTAssertLessThan(rate!.kgPerWeek, -0.38)

        let ewma = TrendWeightCalculator.trendChange(
            overDays: 14, in: TrendWeightCalculator.computeTrend(weighings: weighings)
        )! / 2
        XCTAssertGreaterThan(ewma, -0.30, "fixture sanity: the EWMA lags here")
    }

    func test_single_salty_day_spike_barely_moves_the_rate() {
        var weighings = (0...20).map { ago in
            WeightEntry(weight: 82 - 0.5 / 7 * Double(20 - ago), date: day(ago))
        }
        weighings[18] = WeightEntry(weight: weighings[18].weight + 1.8, date: weighings[18].date)
        let rate = TrendWeightCalculator.robustRate(weighings: weighings, endingAt: Date())!
        XCTAssertEqual(rate.kgPerWeek, -0.5, accuracy: 0.05)
    }

    func test_needs_enough_weigh_in_days_and_span() {
        let sparse = (0..<7).map { WeightEntry(weight: 80, date: day($0 * 3)) }
        XCTAssertNil(TrendWeightCalculator.robustRate(weighings: sparse, endingAt: Date()),
                     "7 weigh-ins are below the minimum of 8")
        let short = (0..<10).map { WeightEntry(weight: 80, date: day($0)) }
        XCTAssertNil(TrendWeightCalculator.robustRate(weighings: short, endingAt: Date()),
                     "9 days of span are below the minimum of 14")
    }

    func test_daily_weigh_ins_keep_one_entry_per_day() {
        let weighings = [
            WeightEntry(weight: 81.0, date: day(0, hour: 21)),
            WeightEntry(weight: 80.2, date: day(0, hour: 7)),
            WeightEntry(weight: 80.5, date: day(1, hour: 8)),
        ]
        XCTAssertEqual(TrendWeightCalculator.morningWeighIns(weighings).count, 2)
    }

    func test_same_day_duplicates_do_not_count_twice_in_trend() {
        var weighings = (0..<6).map { WeightEntry(weight: 80, date: day(5 - $0)) }
        weighings.append(WeightEntry(weight: 85, date: day(0, hour: 22)))
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.last!.trend, 80, accuracy: 0.001)
    }

    func test_goal_window_is_plus_minus_ten_percent() {
        XCTAssertTrue(DayGoalWindow.contains(kcal: 1_800, goal: 2_000))
        XCTAssertTrue(DayGoalWindow.contains(kcal: 2_200, goal: 2_000))
        XCTAssertFalse(DayGoalWindow.contains(kcal: 1_790, goal: 2_000))
        XCTAssertFalse(DayGoalWindow.contains(kcal: 2_210, goal: 2_000))
        XCTAssertFalse(DayGoalWindow.contains(kcal: 100, goal: 0))
    }
}
