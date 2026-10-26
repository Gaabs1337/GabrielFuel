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

    func test_parseProduct_readsSecondaryNutrients() {
        let parsed = OpenFoodFactsService.parseProduct(product(nutriments: [
            "energy-kcal_100g": 100.0,
            "sugars_100g": 12.5,
            "fiber_100g": 3.0,
            "salt_100g": 0.5,
        ]))
        XCTAssertEqual(parsed?.sugarPer100g ?? 0, 12.5, accuracy: 0.01)
        XCTAssertEqual(parsed?.fiberPer100g ?? 0, 3.0, accuracy: 0.01)
        XCTAssertEqual(parsed?.saltPer100g ?? 0, 0.5, accuracy: 0.01)
    }

    func test_parseProduct_secondaryNutrientsNilWhenMissing() {
        let parsed = OpenFoodFactsService.parseProduct(product(nutriments: ["energy-kcal_100g": 100.0]))
        XCTAssertNil(parsed?.sugarPer100g)
        XCTAssertNil(parsed?.fiberPer100g)
        XCTAssertNil(parsed?.saltPer100g)
    }
}

final class SecondaryNutrientMathTests: XCTestCase {

    func test_foodItem_micros_scaleWithGrams() {
        let item = FoodItem(
            name: "Test", caloriesPer100: 100,
            sugarPer100: 10, fiberPer100: 4, saltPer100: 1
        )
        let m = item.micros(grams: 50)
        XCTAssertEqual(m.sugar ?? 0, 5, accuracy: 0.001)
        XCTAssertEqual(m.fiber ?? 0, 2, accuracy: 0.001)
        XCTAssertEqual(m.salt ?? 0, 0.5, accuracy: 0.001)
    }

    func test_foodItem_micros_nilWhenUnset() {
        let item = FoodItem(name: "Test", caloriesPer100: 100)
        let m = item.micros(grams: 100)
        XCTAssertNil(m.sugar)
        XCTAssertNil(m.fiber)
        XCTAssertNil(m.salt)
    }

    func test_microSummaryLine_hiddenWithoutValues() {
        XCTAssertNil(MicroSummaryLine.text(sugar: nil, fiber: nil, salt: nil))
    }

    func test_microSummaryLine_formatsGermanDecimals() {
        let line = MicroSummaryLine.text(sugar: 12.5, fiber: nil, salt: 1.0)
        XCTAssertEqual(line, "Zucker 12,5g · Salz 1g")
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

    // MARK: Daily sums (statistics-collection path)

    func test_denseDailyValues_oneSlotPerDay_inOrder_zeroForMissingDays() {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -4, to: cal.startOfDay(for: Date()))!
        let day1 = cal.date(byAdding: .day, value: 1, to: start)!
        let day3 = cal.date(byAdding: .day, value: 3, to: start)!
        // One already-merged value per day, as HKStatisticsCollection delivers it.
        let values = HealthKitService.denseDailyValues(
            [start: 8000, day1: 9500, day3: 4200], from: start, days: 4
        )
        XCTAssertEqual(values, [8000, 9500, 0, 4200])
    }

    func test_denseDailyValues_nonPositiveDays_returnsEmpty() {
        XCTAssertEqual(HealthKitService.denseDailyValues([:], from: Date(), days: 0), [])
        XCTAssertEqual(HealthKitService.denseDailyValues([:], from: Date(), days: -3), [])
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
