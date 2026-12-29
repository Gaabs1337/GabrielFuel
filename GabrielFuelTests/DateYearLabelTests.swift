import XCTest
@testable import GabrielFuel

/// The year only appears where a date would otherwise be ambiguous.
final class DateYearLabelTests: XCTestCase {
    private let german = Locale(identifier: "de_DE")

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    // MARK: Axis labels

    func test_axisWithinOneYearNeverShowsTheYear() {
        let axis = YearAwareAxis(from: day(2026, 3, 1), to: day(2026, 3, 30), stride: .day, count: 7)

        XCTAssertFalse(axis.showsYear(at: day(2026, 3, 1), isFirst: true))
        XCTAssertFalse(axis.showsYear(at: day(2026, 3, 8), isFirst: false))
    }

    func test_axisAcrossNewYearMarksFirstLabelAndFirstLabelOfNewYear() {
        let axis = YearAwareAxis(from: day(2025, 12, 1), to: day(2026, 12, 1), stride: .month, count: 1)

        XCTAssertTrue(axis.showsYear(at: day(2025, 12, 1), isFirst: true))
        XCTAssertTrue(axis.showsYear(at: day(2026, 1, 1), isFirst: false))
        XCTAssertFalse(axis.showsYear(at: day(2026, 2, 1), isFirst: false))
        XCTAssertFalse(axis.showsYear(at: day(2026, 12, 1), isFirst: false))
    }

    func test_axisMarksNewYearEvenWhenTheStrideSkipsJanuaryFirst() {
        let axis = YearAwareAxis(from: day(2025, 12, 15), to: day(2026, 1, 20), stride: .weekOfYear, count: 2)

        XCTAssertTrue(axis.showsYear(at: day(2026, 1, 12), isFirst: false))
        XCTAssertFalse(axis.showsYear(at: day(2026, 1, 26), isFirst: false))
    }

    func test_axisLabelPutsTheYearOnItsOwnLine() {
        let axis = YearAwareAxis(from: day(2025, 12, 28), to: day(2026, 1, 3), stride: .day, count: 1)
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(german)

        XCTAssertEqual(axis.label(for: day(2026, 1, 1), isFirst: false, format: format), "1. Jan.\n2026")
        XCTAssertEqual(axis.label(for: day(2026, 1, 2), isFirst: false, format: format), "2. Jan.")
    }

    /// Thirteen monthly columns are too narrow for two four-digit years side by side.
    func test_monthlyAxisShortensTheYearToTwoDigits() {
        let axis = YearAwareAxis(from: day(2025, 12, 1), to: day(2026, 12, 1), stride: .month, count: 1)
        let month = Date.FormatStyle.dateTime.month(.abbreviated).locale(german)

        XCTAssertEqual(axis.label(for: day(2026, 1, 1), isFirst: false, format: month), "Jan\n’26")
    }

    // MARK: Single days

    func test_shortDateShowsTheYearOnlyOutsideTheCurrentYear() {
        let now = day(2026, 1, 3)

        XCTAssertEqual(DateHelper.shortDay(day(2026, 1, 2), now: now), "2. Jan.")
        XCTAssertEqual(DateHelper.shortDay(day(2025, 12, 28), now: now), "28. Dez. 2025")
    }

    func test_fullDayShowsTheYearOnlyOutsideTheCurrentYear() {
        let now = day(2026, 1, 3)

        XCTAssertFalse(DateHelper.fullDay(day(2026, 1, 2), now: now).contains("2026"))
        XCTAssertTrue(DateHelper.fullDay(day(2025, 12, 28), now: now).contains("2025"))
    }
}
