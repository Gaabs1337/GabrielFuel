import SwiftUI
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
        XCTAssertEqual(PortionSource.formatQuantity(1.5), "1,5")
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

    // MARK: - Default opening amount (Stage 5)

    func test_defaultQuantity_namedDefaultUnit_opensAtOneServing() {
        // Default unit is a named serving ("Handvoll", 30 g). A fresh log surface should open
        // at "1 Handvoll", NOT a tiny snapped fraction like 1/8 — that 0.125 default was a
        // seeding bug (grams→Handvoll conversion fired on the initial unit switch).
        let src = PortionSource(displayName: "Mandeln", caloriesPer100: 579,
            proteinPer100: 21, carbsPer100: 22, fatPer100: 49, baseUnit: "g",
            servingOptions: [ServingOption(name: "g", gramEquivalent: 1),
                             ServingOption(name: "Handvoll", gramEquivalent: 30)],
            defaultServingIndex: 1)
        XCTAssertEqual(src.defaultQuantity, 1, accuracy: 0.0001)
    }

    func test_defaultQuantity_baseUnitDefault_opensAt100() {
        // Default unit is the raw g/ml base — open at the conventional 100 (mirrors the
        // "100 g = X kcal" reference shown above the picker), not a lonely 1 g.
        let src = PortionSource(displayName: "Olivenöl", caloriesPer100: 884,
            proteinPer100: 0, carbsPer100: 0, fatPer100: 100, baseUnit: "g",
            servingOptions: [ServingOption(name: "g", gramEquivalent: 1)],
            defaultServingIndex: 0)
        XCTAssertEqual(src.defaultQuantity, 100, accuracy: 0.0001)
    }

    func test_defaultQuantity_clampsOutOfRangeDefaultIndex() {
        // A stored defaultServingIndex past the option list must not crash; it clamps to the
        // last option (here the named "Portion") and still opens at one serving.
        let src = PortionSource(displayName: "X", caloriesPer100: 100, proteinPer100: nil,
            carbsPer100: nil, fatPer100: nil, baseUnit: "g",
            servingOptions: [ServingOption(name: "g", gramEquivalent: 1),
                             ServingOption(name: "Portion", gramEquivalent: 50)],
            defaultServingIndex: 99)
        XCTAssertEqual(src.defaultQuantity, 1, accuracy: 0.0001)
    }

    // MARK: - Composing digit wheels (Stage 6: YAZIO-style multi-wheel picker)

    func test_gramsWheelSet_columnsAreHundredsTensOnes() {
        let ws = PortionSource.gramsWheelSet
        XCTAssertEqual(ws.columns.count, 3)
        XCTAssertEqual(ws.columns[0], stride(from: 0, through: 900, by: 100).map(Double.init)) // hundreds
        XCTAssertEqual(ws.columns[1], stride(from: 0, through: 90, by: 10).map(Double.init))   // tens
        XCTAssertEqual(ws.columns[2], stride(from: 0, through: 9, by: 1).map(Double.init))     // ones
    }

    func test_gramsWheelSet_decomposePicksDigitColumns() {
        let ws = PortionSource.gramsWheelSet
        XCTAssertEqual(ws.indices(for: 137), [1, 3, 7])   // 100 + 30 + 7
        XCTAssertEqual(ws.indices(for: 250), [2, 5, 0])   // 200 + 50 + 0
        XCTAssertEqual(ws.indices(for: 909), [9, 0, 9])   // 900 +  0 + 9
        XCTAssertEqual(ws.indices(for: 0),   [0, 0, 0])
    }

    func test_gramsWheelSet_decomposeComposeRoundTrip() {
        let ws = PortionSource.gramsWheelSet
        for g in [0.0, 7, 30, 100, 137, 250, 505, 999] {
            XCTAssertEqual(ws.value(forIndices: ws.indices(for: g)), g, accuracy: 0.0001)
        }
    }

    func test_gramsWheelSet_clampsAboveMax() {
        let ws = PortionSource.gramsWheelSet
        // 999 is the max representable (900 + 90 + 9); anything larger clamps to it.
        XCTAssertEqual(ws.value(forIndices: ws.indices(for: 1500)), 999, accuracy: 0.0001)
    }

    func test_gramsWheelSet_snapsTypedDecimalToNearestGram() {
        let ws = PortionSource.gramsWheelSet
        XCTAssertEqual(ws.value(forIndices: ws.indices(for: 137.6)), 138, accuracy: 0.0001)
        XCTAssertEqual(ws.value(forIndices: ws.indices(for: 137.4)), 137, accuracy: 0.0001)
    }

    func test_servingsWheelSet_columnsAreWholeAndFraction() {
        let ws = PortionSource.servingsWheelSet
        XCTAssertEqual(ws.columns.count, 2)
        XCTAssertEqual(ws.columns[0], stride(from: 0, through: 20, by: 1).map(Double.init)) // wholes
        XCTAssertEqual(ws.columns[1].first, 0)
        XCTAssertEqual(ws.columns[1].count, 7)  // 0, 1/8, 1/4, 1/3, 1/2, 2/3, 3/4
        XCTAssertEqual(ws.columns[1].last ?? -1, 0.75, accuracy: 0.0001)
        XCTAssertTrue(ws.columns[1].contains { abs($0 - 1.0 / 3.0) < 0.0001 })
    }

    func test_servingsWheelSet_decomposeWholePlusFraction() {
        let ws = PortionSource.servingsWheelSet
        XCTAssertEqual(ws.indices(for: 1.5),  [1, 4])   // 1 + 1/2 (fraction index 4)
        XCTAssertEqual(ws.indices(for: 0.25), [0, 2])   // 0 + 1/4
        XCTAssertEqual(ws.indices(for: 3),    [3, 0])   // whole only
    }

    func test_servingsWheelSet_decomposeComposeRoundTrip() {
        let ws = PortionSource.servingsWheelSet
        for v in [0.0, 0.125, 0.25, 1.0 / 3.0, 0.5, 2.0 / 3.0, 0.75, 1, 1.5, 3.75] {
            XCTAssertEqual(ws.value(forIndices: ws.indices(for: v)), v, accuracy: 0.0001)
        }
    }

    func test_servingsWheelSet_snapsFractionToNearest() {
        let ws = PortionSource.servingsWheelSet
        // 0.4 → nearest fraction 1/3 (whole 0). Mirrors snapQuantity(0.4) → 1/3.
        XCTAssertEqual(ws.value(forIndices: ws.indices(for: 0.4)), 1.0 / 3.0, accuracy: 0.0001)
    }

    func test_servingsWheelSet_valueInGapAboveTopFractionRoundsUpToWhole() {
        let ws = PortionSource.servingsWheelSet
        // The fraction column tops out at 3/4 (0.75), so values in the gap (0.75, 1.0) must snap to
        // the *nearest representable* combination — not greedily floor the whole to 0 and clamp the
        // fraction. 0.9 is closer to 1.0 than to 3/4, so it rounds UP to a whole 1, not down to 3/4.
        XCTAssertEqual(ws.value(forIndices: ws.indices(for: 0.9)), 1.0, accuracy: 0.0001)
        XCTAssertEqual(ws.value(forIndices: ws.indices(for: 1.9)), 2.0, accuracy: 0.0001)
        // Just below the midpoint still rounds down to 3/4.
        XCTAssertEqual(ws.value(forIndices: ws.indices(for: 0.8)), 0.75, accuracy: 0.0001)
    }

    func test_wheelSet_baseUnitUsesGramDigits_namedUsesWholeFraction() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Stück", gramEquivalent: 150)])
        XCTAssertEqual(src.wheelSet(forOptionAt: 0).columns.count, 3)  // grams: hundreds/tens/ones
        XCTAssertEqual(src.wheelSet(forOptionAt: 1).columns.count, 2)  // servings: whole + fraction
    }

    func test_fractionGlyph_mapsCommonFractionsToUnicode() {
        XCTAssertEqual(PortionSource.fractionGlyph(0.125), "⅛")
        XCTAssertEqual(PortionSource.fractionGlyph(0.25), "¼")
        XCTAssertEqual(PortionSource.fractionGlyph(1.0 / 3.0), "⅓")
        XCTAssertEqual(PortionSource.fractionGlyph(0.5), "½")
        XCTAssertEqual(PortionSource.fractionGlyph(2.0 / 3.0), "⅔")
        XCTAssertEqual(PortionSource.fractionGlyph(0.75), "¾")
    }

    func test_fractionGlyph_nilForNonFractions() {
        XCTAssertNil(PortionSource.fractionGlyph(0))     // whole, shown as "0"
        XCTAssertNil(PortionSource.fractionGlyph(1))     // whole
        XCTAssertNil(PortionSource.fractionGlyph(0.4))   // not a wheel fraction
    }

    // MARK: - Last-used-portion memory (QW1)

    func test_selectionForLastServings_matchingLabelSelectsThatOption() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Portion", gramEquivalent: 50)])
        // Last logged "2 Portion" → option index 1 (the "Portion" unit) with the remembered 2.
        let sel = src.selection(forLastServings: 2, label: "Portion")
        XCTAssertEqual(sel.optionIndex, 1)
        XCTAssertEqual(sel.quantity, 2, accuracy: 0.0001)
    }

    func test_selectionForLastServings_unknownOrNilLabelFallbacks() {
        let src = PortionSource(displayName: "X", caloriesPer100: 100, proteinPer100: nil,
            carbsPer100: nil, fatPer100: nil, baseUnit: "g",
            servingOptions: [ServingOption(name: "g", gramEquivalent: 1),
                             ServingOption(name: "Portion", gramEquivalent: 50)],
            defaultServingIndex: 1)
        // A deleted/renamed NAMED label must NOT carry its count onto a foreign
        // unit ("3 Becher" à 200 g ≠ "3 Portionen" à 50 g) → default amount.
        let unknown = src.selection(forLastServings: 3, label: "Becher")
        XCTAssertEqual(unknown.optionIndex, 1)
        XCTAssertEqual(unknown.quantity, 1, accuracy: 0.0001)
        // nil = legacy pre-servingLabel entry whose `servings` WAS the portion
        // count → quantity carries onto the default unit.
        let nilLabel = src.selection(forLastServings: 3, label: nil)
        XCTAssertEqual(nilLabel.optionIndex, 1)
        XCTAssertEqual(nilLabel.quantity, 3, accuracy: 0.0001)
    }

    func test_selectionForLastServings_baseUnitLabelKeepsGramsOnBaseDefault() {
        // Old label "g" + base-unit default → "250 g" stays 250 g (not reset to 100).
        let src = PortionSource(displayName: "X", caloriesPer100: 100, proteinPer100: nil,
            carbsPer100: nil, fatPer100: nil, baseUnit: "g",
            servingOptions: [ServingOption(name: "g", gramEquivalent: 1)],
            defaultServingIndex: 0)
        let sel = src.selection(forLastServings: 250, label: "g")
        XCTAssertEqual(sel.optionIndex, 0)
        XCTAssertEqual(sel.quantity, 250, accuracy: 0.0001)
    }

    func test_selectionForLastServings_matchesUnitCaseAndUmlautInsensitively() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Stück", gramEquivalent: 30)])
        let sel = src.selection(forLastServings: 2, label: "STÜCK")
        XCTAssertEqual(sel.optionIndex, 1)
        XCTAssertEqual(sel.quantity, 2, accuracy: 0.0001)
    }

    func test_selectionForLastServings_nonPositiveServingsFallsBackToDefault() {
        let src = makeSource([ServingOption(name: "g", gramEquivalent: 1),
                              ServingOption(name: "Portion", gramEquivalent: 50)])
        // servings <= 0 is meaningless → fall back to the default (base unit, 100 g here).
        let sel = src.selection(forLastServings: 0, label: "Portion")
        XCTAssertEqual(sel.optionIndex, 0)
        XCTAssertEqual(sel.quantity, 100, accuracy: 0.0001)
    }
}

final class RecipeIngredientAmountTests: XCTestCase {
    private func topfen() -> FoodItem {
        FoodItem(name: "Topfen", caloriesPer100: 100, servingOptions: [
            ServingOption(name: "g", gramEquivalent: 1), ServingOption(name: "Portion", gramEquivalent: 125),
        ], defaultServingIndex: 1, source: .manual)
    }

    func test_loggedGramsBecomeServings() {
        XCTAssertEqual(topfen().defaultServings(forLogged: 250, label: "g"), 2, accuracy: 0.001)
        XCTAssertEqual(topfen().defaultServings(forLogged: 3, label: "Portion"), 3, accuracy: 0.001)
    }

    func test_repairsMealsSavedWithGramsAsServings() {
        let broken = RecipeIngredient(foodItem: topfen(), foodName: "Topfen", servings: 250, calories: 250)
        XCTAssertEqual(broken.consistentServings, 2, accuracy: 0.001)
        let edited = RecipeIngredient(foodItem: topfen(), foodName: "Topfen", servings: 1, calories: 150)
        XCTAssertEqual(edited.consistentServings, 1, "a corrected food keeps the typed amount")
    }
}

final class EnergyUnitTests: XCTestCase {
    private var original = false
    override func setUp() { original = Energy.useKJ }
    override func tearDown() { Energy.useKJ = original }

    func test_decimalsUseAComma() {
        XCTAssertEqual(String(german: "%.1f kg", 82.4), "82,4 kg")
        XCTAssertEqual(String(german: "%+.2f kg/W", -0.5), "-0,50 kg/W")
    }

    func test_textFollowsTheChosenUnit() {
        Energy.useKJ = false
        XCTAssertEqual(Energy.text(500), "500 kcal")
        XCTAssertEqual(Energy.spoken(1800), "1800 Kilokalorien")
        Energy.useKJ = true
        XCTAssertEqual(Energy.text(100), "418 kJ")
        XCTAssertEqual(Energy.spoken(1800), "7531 Kilojoule")
        XCTAssertEqual(Energy.remaining(goal: 2200, eaten: 1095), 4624, "9205 − 4581, as on the ring")
        XCTAssertEqual(Energy.kcal(fromInput: 4184), 1000, accuracy: 0.001)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: Energy.Preference.key), "Siri reads it without a view")
    }

    func test_fieldConvertsWhatIsTyped() {
        var kcal = 123.4
        let raw = Binding(get: { kcal }, set: { kcal = $0 })
        Energy.useKJ = false
        XCTAssertEqual(Energy.field(raw).wrappedValue, 123.4)
        Energy.useKJ = true
        let field = Energy.field(raw)
        XCTAssertEqual(field.wrappedValue, 516)
        field.wrappedValue = 516
        XCTAssertEqual(kcal, 123.4, "committing an untouched field must not change the food")
        field.wrappedValue = 8400
        XCTAssertEqual(field.wrappedValue, 8400)
        XCTAssertEqual(kcal, 2007.65, accuracy: 0.01)
    }

    func test_widgetShowsTheChosenUnit() throws {
        var snapshot = FuelWidgetSnapshot(dayStart: 0, consumed: 1000, goal: 2000, protein: 0, carbs: 0, fat: 0)
        XCTAssertEqual(snapshot.energyUnit, "kcal")
        snapshot.usesKilojoules = true
        let decoded = try JSONDecoder().decode(FuelWidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.energyUnit, "kJ")
        XCTAssertEqual(decoded.shown(decoded.consumed), 4184)
    }
}
