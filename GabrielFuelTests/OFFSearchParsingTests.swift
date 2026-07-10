import XCTest
@testable import GabrielFuel

final class OFFSearchParsingTests: XCTestCase {
    /// Search-a-licious returns hits[] with the ranking signals we now read.
    func test_parses_search_a_licious_hit_with_signals() {
        let dict: [String: Any] = [
            "product_name": "Chiquita Banane",
            "code": "1234567890123",
            "nutriments": ["energy-kcal_100g": 89.0, "proteins_100g": 1.1, "carbohydrates_100g": 20.0, "fat_100g": 0.3],
            "categories_tags": ["en:fruits", "en:bananas"],
            "nova_group": 1,
            "unique_scans_n": 812,
            "completeness": 0.85,
            "serving_size": "118g",
            "image_front_small_url": "https://x/y.jpg",
            "_id": "1234567890123"
        ]
        let p = OpenFoodFactsService.parseProduct(dict)
        XCTAssertEqual(p?.name, "Chiquita Banane")
        XCTAssertEqual(p?.caloriesPer100g, 89.0)
        XCTAssertEqual(p?.categoriesTags, ["en:fruits", "en:bananas"])
        XCTAssertEqual(p?.novaGroup, 1)
        XCTAssertEqual(p?.uniqueScansN, 812)
        XCTAssertEqual(p?.completeness ?? 0, 0.85, accuracy: 0.001)
    }

    func test_parses_legacy_nova_groups_tags_form() {
        let dict: [String: Any] = [
            "product_name": "Chips",
            "nutriments": ["energy-kcal_100g": 500.0],
            "nova_groups_tags": ["en:4-ultra-processed-food-and-drink-products"]
        ]
        XCTAssertEqual(OpenFoodFactsService.parseProduct(dict)?.novaGroup, 4)
    }

    /// Legacy products[] entries (no signals) still parse — fields default to nil.
    func test_parses_legacy_product_without_signals() {
        let dict: [String: Any] = [
            "product_name": "Banane",
            "nutriments": ["energy-kcal_100g": 89.0]
        ]
        let p = OpenFoodFactsService.parseProduct(dict)
        XCTAssertEqual(p?.name, "Banane")
        XCTAssertNil(p?.uniqueScansN)
        XCTAssertEqual(p?.categoriesTags, [])
    }

    func test_user_agent_uses_required_format() {
        XCTAssertTrue(OpenFoodFactsService.userAgentValue.contains("/"))
        XCTAssertTrue(OpenFoodFactsService.userAgentValue.contains("("))
        XCTAssertTrue(OpenFoodFactsService.userAgentValue.contains("@"))
    }

    func test_parse_preserves_brand_country_and_builds_recognizable_display_name() {
        let raw: [String: Any] = [
            "product_name": "Protein Coffee",
            "brands": "Milfina",
            "countries_tags": ["en:austria"],
            "nutriments": ["energy-kcal_100g": 64.0]
        ]
        let product = OpenFoodFactsService.parseProduct(raw)
        XCTAssertEqual(product?.brand, "Milfina")
        XCTAssertEqual(product?.countriesTags, ["en:austria"])
        XCTAssertEqual(product?.displayName, "Milfina Protein Coffee")
    }
}
