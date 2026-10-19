import XCTest
@testable import GabrielFuel

final class StatsRangeTests: XCTestCase {
    func test_pickerRangesExposeExactInclusiveDayCounts() {
        XCTAssertEqual(TimeRange.week.calendarDayCount, 7)
        XCTAssertEqual(TimeRange.month.calendarDayCount, 30)
        XCTAssertEqual(TimeRange.quarter.calendarDayCount, 90)
        XCTAssertEqual(TimeRange.year.calendarDayCount, 365)
        XCTAssertNil(TimeRange.custom.calendarDayCount)
    }

    func test_weekRangeBuildsExactlySevenDailyPointsIncludingToday() {
        let viewModel = StatsViewModel()
        viewModel.timeRange = .week

        let stats = viewModel.dailyStats(from: [])

        XCTAssertEqual(stats.count, 7)
        XCTAssertTrue(DateHelper.isSameDay(stats.last?.date ?? .distantPast, Date()))
    }

    func test_monthRangeBuildsExactlyThirtyDailyPointsIncludingToday() {
        let viewModel = StatsViewModel()
        viewModel.timeRange = .month

        XCTAssertEqual(viewModel.dailyStats(from: []).count, 30)
    }
}
