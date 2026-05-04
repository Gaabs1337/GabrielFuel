import XCTest
@testable import GabrielFuel

final class AdaptiveAlgorithmServiceTests: XCTestCase {
    // MARK: TDEE estimation (Tier 1)

    func test_tdee_tier1_simple_no_weight_change() {
        // User logs 2200 kcal/day for 14 days, no weight change → TDEE = 2200
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let trend14dAgo = 80.0
        let trendToday = 80.0
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: trendToday - trend14dAgo
        )
        XCTAssertEqual(tdee, 2200, accuracy: 1)
    }

    func test_tdee_tier1_500g_loss_in_14d_at_2200kcal() {
        // 14d × 2200 logged, lost 0.5 kg → TDEE = 2200 + (0.5 * 7700)/14 = 2475
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: -0.5
        )
        XCTAssertEqual(tdee, 2475, accuracy: 1)
    }

    func test_tdee_tier1_returns_nil_with_too_few_logs() {
        let logs: [LogEntry] = []
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(logs14d: logs, trendChange14d: 0)
        XCTAssertNil(tdee)
    }
}

enum TestDates {
    static func dateFor(daysAgo: Int) -> Date {
        Calendar.current.startOfDay(for: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)))
    }
}
