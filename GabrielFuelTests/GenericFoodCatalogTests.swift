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
}
