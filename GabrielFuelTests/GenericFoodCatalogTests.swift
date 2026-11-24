import XCTest
@testable import GabrielFuel

final class GenericFoodCatalogTests: XCTestCase {
    func test_bundled_catalog_loads_and_is_valid() {
        let all = GenericFoodCatalog.shared.all
        XCTAssertEqual(all.count, 5_663)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "catalog IDs must be unique")
        XCTAssertEqual(
            Set(all.map { FoodTextNormalizer.matchKey($0.name) }).count,
            all.count,
            "catalog names must be unique under the exact app match-key"
        )
        for food in all {
            XCTAssertFalse(food.name.isEmpty)
            XCTAssertGreaterThan(food.kcal, 0)
            XCTAssertTrue(food.baseUnit == "g" || food.baseUnit == "ml")
            XCTAssertTrue([food.protein, food.carbs, food.fat, food.sugar, food.fiber, food.salt]
                .compactMap { $0 }
                .allSatisfy { $0 >= 0 && $0 <= 100 })
            if let sugar = food.sugar, let carbs = food.carbs {
                XCTAssertLessThanOrEqual(sugar, carbs + 0.01, "sugar exceeds carbs for \(food.id)")
            }
            XCTAssertEqual(food.defaultServingName == nil, food.defaultServingGrams == nil)
            if let grams = food.defaultServingGrams { XCTAssertGreaterThan(grams, 0) }
        }
    }

    func test_processed_catalog_rows_are_not_rewarded_as_unprocessed_staples() {
        let all = GenericFoodCatalog.shared.all
        XCTAssertEqual(all.first { $0.id == "core-banane" }?.novaGroup, 1)
        XCTAssertNil(all.first { $0.id == "ff-mcdonalds-big-mac" }?.novaGroup)
        XCTAssertNil(all.first { $0.id == "br-clever-magertopfen" }?.novaGroup)
        XCTAssertNil(all.first { $0.id == "dish-doener-kebab" }?.novaGroup)
    }

    func test_search_finds_banane_by_exact_and_plural_and_substring() {
        XCTAssertTrue(GenericFoodCatalog.shared.search("Banane").contains { $0.name == "Banane" })
        XCTAssertTrue(GenericFoodCatalog.shared.search("Bananen").contains { $0.name == "Banane" })
        XCTAssertTrue(GenericFoodCatalog.shared.search("bana").contains { $0.name == "Banane" })
    }

    func test_search_empty_query_returns_nothing() {
        XCTAssertTrue(GenericFoodCatalog.shared.search("   ").isEmpty)
    }

    func test_verified_product_barcode_resolves_offline() {
        let food = GenericFoodCatalog.shared.lookup(barcode: "4066447657715")
        XCTAssertEqual(food?.name, "Sportness Proteingetränk Clear Whey Drink Wildberry")
        XCTAssertEqual(food?.kcal, 17)
        XCTAssertNil(GenericFoodCatalog.shared.lookup(barcode: "0000000000000"))
    }

    // MARK: - Performance locks. The catalog is warmed off-main at app start
    // (GabrielFuelApp), but init cost still gates the first search after a cold
    // start on older devices, and search runs on EVERY keystroke.

    /// Full init: JSON decode + normalize/matchKey/tokens for all ~5.6k foods.
    func test_perf_catalog_cold_init() {
        measure {
            _ = GenericFoodCatalog(bundle: .main)
        }
    }

    /// Per-keystroke cost: worst-case short prefix that token-matches broadly.
    func test_perf_catalog_search_short_prefix() {
        let catalog = GenericFoodCatalog.shared
        measure {
            _ = catalog.search("ka", limit: 200)
            _ = catalog.search("banane", limit: 200)
            _ = catalog.search("big mac", limit: 200)
        }
    }

    // MARK: - Real end-to-end search scenarios (catalog + reranker), proving the
    // user's actual queries resolve correctly against the shipped catalog.

    private func rankedTop(_ query: String, _ n: Int = 5) -> [String] {
        let foods = GenericFoodCatalog.shared.search(query, limit: 200)
        let ranked = FoodSearchRanker.rank(query: query, items: foods, name: { $0.name }, candidate: { f in
            RankableCandidate(name: f.name, source: .generic, isFavorite: false, isRecent: false,
                              novaGroup: f.novaGroup, isGenericCategory: f.category != nil,
                              uniqueScansN: nil, completeness: nil)
        })
        return ranked.prefix(n).map { $0.name }
    }

    func test_real_search_scenarios_rank_the_right_food_first() {
        let cases: [(q: String, top: (String) -> Bool, desc: String)] = [
            ("Banane",       { $0 == "Banane" },                         "Banane"),
            ("Big Mac",      { $0.contains("Big Mac") },                 "a Big Mac"),
            ("ESN",          { $0.hasPrefix("ESN") },                    "an ESN product"),
            ("Matcha Latte", { $0 == "Matcha Latte" },                   "Matcha Latte"),
        ]
        for c in cases {
            let top = rankedTop(c.q)
            print("🔎 '\(c.q)' → \(top)")
            XCTAssertFalse(top.isEmpty, "no results for '\(c.q)'")
            XCTAssertTrue(c.top(top[0]), "expected \(c.desc) on top for '\(c.q)', got \(top)")
        }
    }

    func test_partial_multiword_query_finds_the_food() {
        // Exercises the multi-word token-prefix fix (B1): partial words across tokens.
        XCTAssertTrue(GenericFoodCatalog.shared.search("matcha lat", limit: 200).contains { $0.name == "Matcha Latte" })
        XCTAssertTrue(GenericFoodCatalog.shared.search("big m", limit: 200).contains { $0.name.contains("Big Mac") })
    }

    func test_typo_fallback_finds_staples() {
        let catalog = GenericFoodCatalog.shared
        XCTAssertTrue(catalog.search("Bananne").contains { $0.name == "Banane" })
        XCTAssertTrue(catalog.search("joghurd").contains { $0.name.lowercased().contains("joghurt") })
        XCTAssertTrue(catalog.search("Haferflockn").contains { $0.name.lowercased().contains("haferflocken") })
        // A correct spelling never pulls in fuzzy neighbours.
        XCTAssertFalse(catalog.search("Banane").contains { $0.name.lowercased().hasPrefix("bohne") })
    }

    func test_shortened_names_stay_searchable_by_their_official_wording() {
        let catalog = GenericFoodCatalog.shared
        let shortened = catalog.all.filter { !($0.searchAliases ?? []).isEmpty }
        XCTAssertGreaterThan(shortened.count, 500)
        XCTAssertTrue(catalog.search("Sahnepulver").contains { $0.name.hasPrefix("Milchpulver") })
        XCTAssertTrue(catalog.search("gebraten ohne Fett").count > 20)
        for food in shortened { XCTAssertLessThan(food.name.count, food.searchAliases![0].count) }
    }

    func test_austrian_terms_find_their_german_rows() {
        let catalog = GenericFoodCatalog.shared
        XCTAssertTrue(catalog.search("Fisolen").contains { $0.name.hasPrefix("Bohne grün") })
        XCTAssertTrue(catalog.search("Eierschwammerl").contains { $0.name.hasPrefix("Pfifferling") })
        XCTAssertTrue(catalog.search("Vogerlsalat").contains { $0.name.hasPrefix("Feldsalat") })
        XCTAssertTrue(catalog.search("Kren").contains { $0.name.hasPrefix("Meerrettich") })
        XCTAssertTrue(catalog.search("Germknödel").contains { $0.id == "dish-germknoedel" })
        XCTAssertTrue(catalog.search("Topfenstrudel").contains { $0.name.hasPrefix("Quarkstrudel") })
    }

    func test_curated_rows_get_a_category_and_trace_macros_are_filled() {
        let all = GenericFoodCatalog.shared.all
        XCTAssertLessThan(all.filter { $0.category == nil }.count, 60)
        XCTAssertEqual(all.first { $0.id == "dish-doener" }?.category, "dish")
        let juice = all.first { $0.name == "Orangensaft" }
        XCTAssertNotNil(juice?.fat)
    }

    func test_fuzzy_distance() {
        XCTAssertEqual(FuzzyMatch.distance("joghurd", "joghurt", limit: 2), 1)
        XCTAssertEqual(FuzzyMatch.distance("bnaane", "banane", limit: 2), 1) // transposition
        XCTAssertTrue(FuzzyMatch.isClose("bananne", "banane"))
        XCTAssertFalse(FuzzyMatch.isClose("reis", "eis"))   // < 4 letters on one side stays exact-ish
        XCTAssertFalse(FuzzyMatch.isClose("milch", "kirsch"))
    }
}
