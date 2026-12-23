import XCTest
@testable import GabrielFuel

final class WeeklyCheckinComputationTests: XCTestCase {
    /// End-to-end: user is on track → suggestion = currentTarget (no change).
    func test_on_track_user_gets_zero_adjustment() {
        // A 45-day linear fixture gives EWMA time to settle. Its observed
        // fortnight rate lands within the controller's ±0.10 kg/week deadband.
        let weighings = makeStableWeighings(
            startWeight: 85,
            dailyChange: -0.5 / 7,
            count: 45
        )
        let logs = makeStableLogs(perDay: 2_200, days: 14)

        let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings,
            logs: logs,
            currentTarget: 2_200,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )

        XCTAssertEqual(suggestion.reasonCode, .trendOnTrack)
        XCTAssertEqual(suggestion.suggestedTarget, 2_200)
        XCTAssertEqual(suggestion.kcalDiff, 0)
    }

    /// Confidence gate trips on too-few weighings.
    func test_insufficient_weighings_blocks_suggestion() {
        let weighings = (0..<3).map { i in
            WeightEntry(weight: 80.0, date: TestDates.dateFor(daysAgo: 3 - i))
        }
        let logs = makeStableLogs(perDay: 2200, days: 14)
        let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings,
            logs: logs,
            currentTarget: 2200,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )
        XCTAssertNil(suggestion.suggestedTarget)
        XCTAssertEqual(suggestion.reasonCode, .insufficientWeighings)
    }

    /// User losing slower than goal → trend lag → reduce kcal.
    func test_trend_lag_reduces_calories() {
        let weighings = makeStableWeighings(
            startWeight: 80.0, dailyChange: -0.0357, count: 30 // -0.25 kg/wk
        )
        let logs = makeStableLogs(perDay: 2200, days: 14)
        let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings,
            logs: logs,
            currentTarget: 2200,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )
        XCTAssertNotNil(suggestion.suggestedTarget)
        XCTAssertLessThan(suggestion.suggestedTarget!, 2200)
        XCTAssertEqual(suggestion.reasonCode, .trendLag)
    }

    // Helpers
    private func makeStableWeighings(startWeight: Double, dailyChange: Double, count: Int) -> [WeightEntry] {
        (0..<count).map { i in
            WeightEntry(
                weight: startWeight + dailyChange * Double(i),
                date: TestDates.dateFor(daysAgo: count - i)
            )
        }
    }

    private func makeStableLogs(perDay: Double, days: Int) -> [LogEntry] {
        (0..<days).map { i in
            LogEntry(
                foodName: "x", calories: perDay,
                mealType: .breakfast, date: TestDates.dateFor(daysAgo: days - i)
            )
        }
    }
}

extension WeeklyCheckinComputationTests {
    /// Clearly wrong target + dense, clean data + a previous estimate → the step
    /// may exceed 150 (up to 300). The same data without a previous estimate
    /// stays at the normal cap.
    func test_confident_data_allows_bigger_step() {
        // Maintaining weight while eating 2 600 → TDEE ≈ 2 600; target 1 800 for
        // a -0.5 kg/week cut wants ≈ 2 050.
        let weighings = makeStableWeighings(startWeight: 80, dailyChange: 0, count: 28)
        let logs = makeStableLogs(perDay: 2_600, days: 14)

        let confident = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings, logs: logs, currentTarget: 1_600,
            goalRateKgPerWeek: -0.5, mode: .cut, previousTDEE: 2_600
        )
        XCTAssertEqual(confident.kcalDiff, 300)

        let first = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings, logs: logs, currentTarget: 1_600,
            goalRateKgPerWeek: -0.5, mode: .cut, previousTDEE: nil
        )
        XCTAssertEqual(first.kcalDiff, 150)
    }

    func test_noisy_weigh_ins_keep_the_normal_cap() {
        // ±0.6 kg day-to-day swings: the measured rate's error is above the
        // confidence limit, so the step stays at 150 even with a prior.
        let weighings = makeStableWeighings(startWeight: 80, dailyChange: 0, count: 28)
            .enumerated().map { i, entry in
                WeightEntry(weight: entry.weight + (i.isMultiple(of: 2) ? 0.6 : -0.6), date: entry.date)
            }
        let logs = makeStableLogs(perDay: 2_600, days: 14)
        let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings, logs: logs, currentTarget: 1_600,
            goalRateKgPerWeek: -0.5, mode: .cut, previousTDEE: 2_600
        )
        XCTAssertEqual(suggestion.kcalDiff, 150)
    }
}

extension WeeklyCheckinComputationTests {
    /// Checking in at noon: today's half-logged food must not count as a day of
    /// eating little.
    func test_unfinishedTodayDoesNotCountAsIntake() {
        let weighings = makeStableWeighings(startWeight: 80, dailyChange: 0, count: 28)
        let finished = makeStableLogs(perDay: 2_200, days: 14)
        let today = LogEntry(foodName: "x", calories: 1_200, mealType: .breakfast, date: TestDates.dateFor(daysAgo: 0))
        func checkin(_ logs: [LogEntry]) -> AdjustmentSuggestion {
            AdaptiveAlgorithmService.computeWeeklyCheckin(
                weighings: weighings, logs: logs, currentTarget: 2_200, goalRateKgPerWeek: 0, mode: .maintain
            )
        }
        XCTAssertEqual(checkin(finished + [today]).dataSnapshot.avgCaloriesLogged14d ?? 0, 2_200, accuracy: 0.1)
        XCTAssertEqual(checkin(finished + [today]).dataSnapshot.adherenceGap7d ?? 1, 0, accuracy: 0.1)
    }
}
