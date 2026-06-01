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

    // MARK: - Quantity wheel presets, formatting & amount-preserving unit switch (Stage 3)

    private func makeSource(_ options: [ServingOption], baseUnit: String = "g") -> PortionSource {
        PortionSource(displayName: "X", caloriesPer100: 200,
                      proteinPer100: 10, carbsPer100: 20, fatPer100: 5,
                      baseUnit: baseUnit, servingOptions: options, defaultServingIndex: 0)
    }

    func test_servingOption_isBaseUnit() {
        XCTAssertTrue(ServingOption(name: "g", gramEquivalent: 1).isBaseUnit)
        XCTAssertFalse(ServingOption(name: "Portion", gramEquivalent: 50).isBaseUnit)
    }

    func test_quantityPresets_baseUnitUsesWeightStride() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Portion", gramEquivalent: 50)])
        let presets = src.quantityPresets(forOptionAt: 0)
        XCTAssertEqual(presets.first, 25)
        XCTAssertEqual(presets.last, 500)
        XCTAssertTrue(presets.contains(100))
        XCTAssertTrue(presets.allSatisfy { $0 >= 1 })   // weights, never fractions
    }

    func test_quantityPresets_namedUsesFractionList() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Portion", gramEquivalent: 50)])
        let presets = src.quantityPresets(forOptionAt: 1)
        XCTAssertEqual(presets.first ?? 0, 0.125, accuracy: 0.0001)
        XCTAssertEqual(presets.last ?? 0, 4, accuracy: 0.0001)
        XCTAssertTrue(presets.contains { abs($0 - 1.0 / 3.0) < 0.0001 })  // has 1/3
    }

    func test_formatQuantity_fractionsAndIntegers() {
        XCTAssertEqual(PortionSource.formatQuantity(0.125), "1/8")
        XCTAssertEqual(PortionSource.formatQuantity(0.25), "1/4")
        XCTAssertEqual(PortionSource.formatQuantity(1.0 / 3.0), "1/3")
        XCTAssertEqual(PortionSource.formatQuantity(0.5), "1/2")
        XCTAssertEqual(PortionSource.formatQuantity(2.0 / 3.0), "2/3")
        XCTAssertEqual(PortionSource.formatQuantity(0.75), "3/4")
        XCTAssertEqual(PortionSource.formatQuantity(1), "1")
        XCTAssertEqual(PortionSource.formatQuantity(2), "2")
        XCTAssertEqual(PortionSource.formatQuantity(100), "100")
        XCTAssertEqual(PortionSource.formatQuantity(1.5), "1.5")
    }

    func test_closestIndex_picksNearest() {
        let base = [25.0, 50, 75, 100, 125, 150, 200, 250, 300, 400, 500]
        XCTAssertEqual(PortionSource.closestIndex(in: base, to: 89), 3)    // 100
        XCTAssertEqual(PortionSource.closestIndex(in: base, to: 1000), 10) // 500 (last)
        XCTAssertEqual(PortionSource.closestIndex(in: base, to: 0), 0)     // 25 (first)
    }

    func test_snapQuantity_namedAlwaysSnapsToNearestPreset() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Portion", gramEquivalent: 50)])
        XCTAssertEqual(src.snapQuantity(0.4, forOptionAt: 1), 1.0 / 3.0, accuracy: 0.0001) // → 1/3
        XCTAssertEqual(src.snapQuantity(5.0, forOptionAt: 1), 4, accuracy: 0.0001)         // clamps to 4
    }

    func test_snapQuantity_baseUnitPassesThroughFreeTypedValues() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1)])
        // 89 g is off-wheel and far (>0.5) from nearest preset → kept verbatim, not forced to 100.
        XCTAssertEqual(src.snapQuantity(89, forOptionAt: 0), 89, accuracy: 0.0001)
    }

    func test_snapQuantity_baseUnitSnapsWhenNearPreset() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1)])
        // 100.3 g is within 0.5 of preset 100 → snapped to 100.
        XCTAssertEqual(src.snapQuantity(100.3, forOptionAt: 0), 100, accuracy: 0.0001)
    }

    func test_unitSwitch_conservesGrams_baseToNamed() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Portion", gramEquivalent: 50)])
        // 150 g switched to "Portion" (50 g each) → 3 Portion, still 150 g.
        let q = src.convertedQuantity(150, fromOptionAt: 0, toOptionAt: 1)
        XCTAssertEqual(q, 3, accuracy: 0.0001)
        XCTAssertEqual(q * src.option(at: 1).gramEquivalent, 150, accuracy: 0.0001)
    }

    func test_unitSwitch_conservesGrams_namedToBase() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Portion", gramEquivalent: 50)])
        // 3 Portion → grams, conserving 150 g.
        let q = src.convertedQuantity(3, fromOptionAt: 1, toOptionAt: 0)
        XCTAssertEqual(q, 150, accuracy: 0.0001)
    }

    func test_unitSwitch_snapsToNearestWhenNotExactlyRepresentable() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Stück", gramEquivalent: 30)])
        // 100 g ÷ 30 = 3.33 → nearest fraction preset 3. This converts the AMOUNT
        // instead of carrying "100" over, fixing the "150 g → 150 Stück" mislog.
        let q = src.convertedQuantity(100, fromOptionAt: 0, toOptionAt: 1)
        XCTAssertEqual(q, 3, accuracy: 0.0001)
        XCTAssertNotEqual(q, 100)                          // not a naive carry-over
        XCTAssertEqual(q * 30, 90, accuracy: 0.0001)       // within one 30 g step of 100
    }
}
