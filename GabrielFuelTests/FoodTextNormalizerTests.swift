import XCTest
@testable import GabrielFuel

final class FoodTextNormalizerTests: XCTestCase {
    func test_lowercases_trims_and_folds_umlauts() {
        XCTAssertEqual(FoodTextNormalizer.normalize("  Äpfel "), "aepfel")
        XCTAssertEqual(FoodTextNormalizer.normalize("Müsli"), "muesli")
        XCTAssertEqual(FoodTextNormalizer.normalize("WEISSWURST"), "weisswurst")
    }

    func test_strips_german_plural_suffix() {
        XCTAssertEqual(FoodTextNormalizer.matchKey("Bananen"), FoodTextNormalizer.matchKey("Banane"))
        XCTAssertEqual(FoodTextNormalizer.matchKey("Äpfel"), FoodTextNormalizer.matchKey("Apfel"))
    }

    func test_tokenizes_on_spaces_and_punctuation() {
        XCTAssertEqual(FoodTextNormalizer.tokens("Chiquita-Banane, Bio"), ["chiquita", "banane", "bio"])
    }

    func test_austrian_food_names_match_standard_german_catalog_names() {
        XCTAssertTrue(FoodTextNormalizer.matches(query: "Topfen", candidate: "Magerquark"))
        XCTAssertTrue(FoodTextNormalizer.matches(query: "Erdäpfel", candidate: "Kartoffeln gekocht"))
        XCTAssertTrue(FoodTextNormalizer.matches(query: "Schlagobers", candidate: "Schlagsahne"))
        XCTAssertTrue(FoodTextNormalizer.matches(query: "Semmel", candidate: "Weizenbrötchen"))
    }

    func test_partial_multiword_match_works_for_local_foods() {
        XCTAssertTrue(FoodTextNormalizer.matches(
            query: "protein kaf",
            candidate: "Milfina High Protein Kaffee"
        ))
        XCTAssertFalse(FoodTextNormalizer.matches(
            query: "protein van",
            candidate: "Milfina High Protein Kaffee"
        ))
    }
}
