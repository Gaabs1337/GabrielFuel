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
}
