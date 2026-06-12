import XCTest
import SwiftData
@testable import GabrielFuel

/// Regression locks for the 2026-06 audit fixes (HealthKit sync honesty, OFF
/// parsing fallbacks, UserSettings singleton). Each test pins a bug that shipped
/// in a 1.x TestFlight build.
final class OpenFoodFactsParsingTests: XCTestCase {

    private func product(nutriments: [String: Any], name: String? = "Testprodukt") -> [String: Any] {
        var dict: [String: Any] = ["nutriments": nutriments]
        if let name { dict["product_name"] = name }
        return dict
    }

    func test_parseProduct_readsKcalDirectly() {
        let parsed = OpenFoodFactsService.parseProduct(product(nutriments: ["energy-kcal_100g": 250.0]))
        XCTAssertEqual(parsed?.caloriesPer100g ?? 0, 250, accuracy: 0.01)
    }

    func test_parseProduct_fallsBackToKilojoules() {
        // 4184 kJ = exactly 1000 kcal. kJ-only products (common for user-contributed
        // German entries) were silently dropped before the fallback existed.
        let parsed = OpenFoodFactsService.parseProduct(product(nutriments: ["energy-kj_100g": 4184.0]))
        XCTAssertEqual(parsed?.caloriesPer100g ?? 0, 1000, accuracy: 0.01)
    }

    func test_parseProduct_fallsBackToPlainEnergyField() {
        // OFF's bare `energy_100g` is in kJ as well.
        let parsed = OpenFoodFactsService.parseProduct(product(nutriments: ["energy_100g": 2092.0]))
        XCTAssertEqual(parsed?.caloriesPer100g ?? 0, 500, accuracy: 0.01)
    }

    func test_parseProduct_prefersKcalOverKj() {
        let parsed = OpenFoodFactsService.parseProduct(
            product(nutriments: ["energy-kcal_100g": 100.0, "energy-kj_100g": 9999.0])
        )
        XCTAssertEqual(parsed?.caloriesPer100g ?? 0, 100, accuracy: 0.01)
    }

    func test_parseProduct_parsesStringEncodedNumbers() {
        // User-contributed products sometimes encode numbers as strings with comma decimals.
        let parsed = OpenFoodFactsService.parseProduct(
            product(nutriments: ["energy-kcal_100g": "250", "proteins_100g": "12,5"])
        )
        XCTAssertEqual(parsed?.caloriesPer100g ?? 0, 250, accuracy: 0.01)
        XCTAssertEqual(parsed?.proteinPer100g ?? 0, 12.5, accuracy: 0.01)
    }

    func test_parseProduct_nilWithoutAnyEnergy() {
        XCTAssertNil(OpenFoodFactsService.parseProduct(product(nutriments: ["proteins_100g": 10.0])))
    }

    func test_parseProduct_nilWithoutName() {
        XCTAssertNil(OpenFoodFactsService.parseProduct(product(nutriments: ["energy-kcal_100g": 100.0], name: nil)))
    }
}

final class HealthKitSampleDateTests: XCTestCase {

    func test_sampleDate_sameDay_usesActualLogTime() {
        // Same-day entries must carry the real log time — LogEntry.date is midnight,
        // which previously timestamped every meal at 00:00 in Apple Health.
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        XCTAssertEqual(HealthKitService.sampleDate(forDay: day, loggedAt: now), now)
    }

    func test_sampleDate_backdatedDay_usesNoonOfThatDay() {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: -3, to: cal.startOfDay(for: Date()))!
        let result = HealthKitService.sampleDate(forDay: day, loggedAt: Date())
        XCTAssertTrue(cal.isDate(result, inSameDayAs: day))
        XCTAssertEqual(cal.component(.hour, from: result), 12)
        XCTAssertEqual(cal.component(.minute, from: result), 0)
    }
}

final class UserSettingsSingletonTests: XCTestCase {

    @MainActor
    func test_ensuredUserSettings_repeatedCallsBeforeQueryRefresh_returnSameRow() throws {
        let container = try ModelContainer(
            for: UserSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let ctx = container.mainContext

        // Both calls pass an empty array — exactly what two call sites in the same
        // render pass see while the @Query hasn't refreshed yet. The old
        // implementation inserted a second "singleton" row here.
        let first = ctx.ensuredUserSettings(from: [])
        let second = ctx.ensuredUserSettings(from: [])

        XCTAssertTrue(first === second)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<UserSettings>()).count, 1)
    }
}
