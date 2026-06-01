import XCTest
@testable import GabrielFuel

final class WeightCardMetricsTests: XCTestCase {

    // MARK: Goal progress

    func test_goalProgress_cut_halfway() {
        let p = WeightCardMetrics.goalProgress(startKg: 88, currentKg: 84, targetKg: 80)
        XCTAssertEqual(p?.fraction ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(p?.remainingKg ?? 0, -4, accuracy: 0.0001)
    }

    func test_goalProgress_bulk_quarter() {
        let p = WeightCardMetrics.goalProgress(startKg: 70, currentKg: 72, targetKg: 78)
        XCTAssertEqual(p?.fraction ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(p?.remainingKg ?? 0, 6, accuracy: 0.0001)
    }

    func test_goalProgress_clamps_when_overshot() {
        let p = WeightCardMetrics.goalProgress(startKg: 88, currentKg: 79, targetKg: 80)
        XCTAssertEqual(p?.fraction ?? -1, 1.0, accuracy: 0.0001)
    }

    func test_goalProgress_clamps_when_moved_wrong_way() {
        let p = WeightCardMetrics.goalProgress(startKg: 88, currentKg: 90, targetKg: 80)
        XCTAssertEqual(p?.fraction ?? -1, 0.0, accuracy: 0.0001)
    }

    func test_goalProgress_nil_when_span_tiny() {
        XCTAssertNil(WeightCardMetrics.goalProgress(startKg: 80.0, currentKg: 80.0, targetKg: 80.05))
    }

    // MARK: Sparkline

    private static func day(_ daysAgo: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
    }

    func test_sparkline_filters_to_window() {
        let entries = [
            WeightEntry(weight: 90, date: Self.day(40)),
            WeightEntry(weight: 85, date: Self.day(20)),
            WeightEntry(weight: 84, date: Self.day(2)),
        ]
        let data = WeightCardMetrics.sparkline(entries: entries, days: 30)
        XCTAssertEqual(data.rawPoints.count, 2)
        XCTAssertEqual(data.rawPoints.first?.value, 85)
        XCTAssertEqual(data.rawPoints.last?.value, 84)
    }

    func test_sparkline_not_visible_with_one_point() {
        let data = WeightCardMetrics.sparkline(entries: [WeightEntry(weight: 84, date: Self.day(1))], days: 30)
        XCTAssertFalse(data.isVisible)
    }

    func test_sparkline_visible_with_two_points_no_trend() {
        let data = WeightCardMetrics.sparkline(entries: [
            WeightEntry(weight: 85, date: Self.day(10)),
            WeightEntry(weight: 84, date: Self.day(1)),
        ], days: 30)
        XCTAssertTrue(data.isVisible)
        XCTAssertTrue(data.trendPoints.isEmpty)
    }

    func test_sparkline_has_trend_with_five_plus() {
        let entries = (0..<6).map { i in WeightEntry(weight: 85 - Double(i) * 0.2, date: Self.day(12 - i)) }
        let data = WeightCardMetrics.sparkline(entries: entries, days: 30)
        XCTAssertFalse(data.trendPoints.isEmpty)
    }
}
