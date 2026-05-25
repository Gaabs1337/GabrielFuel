import XCTest
import SwiftData
@testable import GabrielFuel

final class ServingMathTests: XCTestCase {
    func test_servingOption_storesNameAndGramEquivalent() {
        let o = ServingOption(name: "Stück", gramEquivalent: 30)
        XCTAssertEqual(o.name, "Stück")
        XCTAssertEqual(o.gramEquivalent, 30, accuracy: 0.0001)
    }

    func test_freshContainer_initializesWithNewSchema() throws {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        let ctx = ModelContext(container)
        let food = FoodItem(name: "Test", caloriesPer100: 200,
                            servingOptions: [ServingOption(name: "Portion", gramEquivalent: 50)],
                            defaultServingIndex: 1)
        ctx.insert(food)
        try ctx.save()
        let fetched = try ctx.fetch(FetchDescriptor<FoodItem>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.servingOptions.count, 2) // base "g" auto-inserted + "Portion"
        XCTAssertEqual(fetched.first?.servingOptions.first?.name, "g")
        XCTAssertEqual(fetched.first?.defaultServingIndex, 1)
    }

    // MARK: - PortionSource conversion + parse (Stage 2)

    func test_totals_per100TimesGrams() {
        let src = PortionSource(displayName: "Pesto", caloriesPer100: 328,
            proteinPer100: 2, carbsPer100: 12, fatPer100: 28, baseUnit: "g",
            servingOptions: [ServingOption(name: "g", gramEquivalent: 1),
                             ServingOption(name: "Portion", gramEquivalent: 50)],
            defaultServingIndex: 1)
        let t1 = src.totals(grams: 50)
        XCTAssertEqual(t1.kcal, 164, accuracy: 0.01)     // Portion ×1
        let t2 = src.totals(grams: 73)
        XCTAssertEqual(t2.kcal, 239.44, accuracy: 0.01)  // 73 g
        XCTAssertEqual(t2.fat ?? 0, 20.44, accuracy: 0.01)
    }

    func test_parseServing_variants() {
        XCTAssertEqual(PortionSource.parseServing("30g").grams, 30)
        XCTAssertEqual(PortionSource.parseServing("30g").baseUnit, "g")
        XCTAssertNil(PortionSource.parseServing("30g").unitLabel)
        XCTAssertEqual(PortionSource.parseServing("1 biscuit (30g)").grams, 30)
        XCTAssertEqual(PortionSource.parseServing("1 biscuit (30g)").unitLabel, "Portion")
        XCTAssertEqual(PortionSource.parseServing("250 ml").baseUnit, "ml")
        XCTAssertEqual(PortionSource.parseServing("250 ml").grams, 250)
        XCTAssertNil(PortionSource.parseServing(nil).grams)
        XCTAssertEqual(PortionSource.parseServing(nil).baseUnit, "g")
    }

    func test_parseServing_prefersNumberAdjacentToUnit() {
        XCTAssertEqual(PortionSource.parseServing("30g").grams, 30)
        XCTAssertEqual(PortionSource.parseServing("1 biscuit (30g)").grams, 30)
        XCTAssertEqual(PortionSource.parseServing("1 biscuit (30g)").unitLabel, "Portion")
        XCTAssertEqual(PortionSource.parseServing("250 ml").grams, 250)
        XCTAssertEqual(PortionSource.parseServing("250 ml").baseUnit, "ml")
        XCTAssertEqual(PortionSource.parseServing("100g (3.5oz)").grams, 100)   // NOT 3.5
        XCTAssertNil(PortionSource.parseServing("1 portion").grams)             // no g/ml token
        XCTAssertNil(PortionSource.parseServing(nil).grams)
        XCTAssertEqual(PortionSource.parseServing(nil).baseUnit, "g")
    }

    func test_option_atIndex_clampsBounds() {
        let src = PortionSource(displayName: "X", caloriesPer100: 100, proteinPer100: nil,
            carbsPer100: nil, fatPer100: nil, baseUnit: "g",
            servingOptions: [ServingOption(name: "g", gramEquivalent: 1)], defaultServingIndex: 0)
        XCTAssertEqual(src.option(at: 99).name, "g")  // clamped, no crash
        XCTAssertEqual(src.option(at: -5).name, "g")
    }
}
