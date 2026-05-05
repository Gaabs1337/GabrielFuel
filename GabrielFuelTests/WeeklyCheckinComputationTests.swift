import XCTest
@testable import GabrielFuel

final class WeeklyCheckinComputationTests: XCTestCase {
    /// End-to-end: user is on track → suggestion = currentTarget (no change).
    func test_on_track_user_gets_zero_adjustment() {
        let weighings = makeStableWeighings(
            startWeight: 80.0, dailyChange: -0.0714, // -0.5 kg/wk = -0.0714/day
            count: 30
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
        XCTAssertEqual(suggestion.suggestedTarget!, 2200, accuracy: 25)
        XCTAssertEqual(suggestion.reasonCode, .trendOnTrack)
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
