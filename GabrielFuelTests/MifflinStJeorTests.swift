import XCTest
@testable import GabrielFuel

final class MifflinStJeorTests: XCTestCase {
    func test_male_30y_180cm_80kg() {
        // 10*80 + 6.25*180 − 5*30 + 5 = 800 + 1125 − 150 + 5 = 1780
        let bmr = MifflinStJeor.bmr(sex: .male, weightKg: 80, heightCm: 180, ageYears: 30)
        XCTAssertEqual(bmr, 1780, accuracy: 0.01)
    }

    func test_female_30y_165cm_60kg() {
        // 10*60 + 6.25*165 − 5*30 − 161 = 600 + 1031.25 − 150 − 161 = 1320.25
        let bmr = MifflinStJeor.bmr(sex: .female, weightKg: 60, heightCm: 165, ageYears: 30)
        XCTAssertEqual(bmr, 1320.25, accuracy: 0.01)
    }

    func test_age_from_birthYear_currentYear2026() {
        let age = MifflinStJeor.ageInYears(birthYear: 1990, today: Self.dateFor(year: 2026, month: 5, day: 1))
        XCTAssertEqual(age, 36)
    }

    func test_age_uses_january_first_assumption() {
        // We don't store birth date, only birth year — so age increments on Jan 1 of any year
        let age = MifflinStJeor.ageInYears(birthYear: 1990, today: Self.dateFor(year: 2026, month: 1, day: 1))
        XCTAssertEqual(age, 36)
    }

    private static func dateFor(year: Int, month: Int, day: Int) -> Date {
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day
        return Calendar(identifier: .gregorian).date(from: c)!
    }
}
