import XCTest
@testable import GabrielFuel

final class GenericFoodCatalogTests: XCTestCase {
    func test_bundled_catalog_loads_and_is_valid() {
        let all = GenericFoodCatalog.shared.all
        XCTAssertGreaterThanOrEqual(all.count, 7)
        for food in all {
            XCTAssertFalse(food.name.isEmpty)
            XCTAssertGreaterThan(food.kcal, 0)
            XCTAssertTrue(food.baseUnit == "g" || food.baseUnit == "ml")
        }
    }

    func test_search_finds_banane_by_exact_and_plural_and_substring() {
        XCTAssertTrue(GenericFoodCatalog.shared.search("Banane").contains { $0.name == "Banane" })
        XCTAssertTrue(GenericFoodCatalog.shared.search("Bananen").contains { $0.name == "Banane" })
        XCTAssertTrue(GenericFoodCatalog.shared.search("bana").contains { $0.name == "Banane" })
    }

    func test_search_empty_query_returns_nothing() {
        XCTAssertTrue(GenericFoodCatalog.shared.search("   ").isEmpty)
    }

    // MARK: - Performance locks. The catalog is warmed off-main at app start
    // (GabrielFuelApp), but init cost still gates the first search after a cold
    // start on older devices, and search runs on EVERY keystroke.

    /// Full init: JSON decode + normalize/matchKey/tokens for all ~4.8k foods.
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
    // user's actual queries resolve correctly against the shipped 4,781-food catalog.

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
}
