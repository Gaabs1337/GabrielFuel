import XCTest
import SwiftUI
@testable import GabrielFuel

// MARK: - Palette exhaustiveness

final class PaletteTests: XCTestCase {

    func test_mealPalette_hasNonDefaultPairForEveryCase() {
        for meal in MealType.allCases {
            let pair = meal.pair
            XCTAssertNotEqual(pair.bg, Color.clear, "MealType.\(meal) bg should not be Color.clear")
            XCTAssertNotEqual(pair.fg, Color.clear, "MealType.\(meal) fg should not be Color.clear")
        }
    }

    func test_macroPalette_hasNonDefaultPairForEveryCase() {
        for macro in Macro.allCases {
            let pair = macro.pair
            XCTAssertNotEqual(pair.bg, Color.clear, "Macro.\(macro) bg should not be Color.clear")
            XCTAssertNotEqual(pair.fg, Color.clear, "Macro.\(macro) fg should not be Color.clear")
        }
    }

    func test_macroLabels_areNonEmpty() {
        for macro in Macro.allCases {
            XCTAssertFalse(macro.label.isEmpty, "Macro.\(macro) label should not be empty")
        }
    }
}

// MARK: - FoodThumbnail.smartInitial fixtures

final class FoodThumbnailInitialTests: XCTestCase {

    // Single significant word → single letter
    func test_singleSignificantWord_Quark() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Quark"), "Q")
    }

    func test_singleSignificantWord_Apfel() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Apfel"), "A")
    }

    func test_singleSignificantWord_Müsli() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Müsli"), "M")
    }

    func test_singleSignificantWord_Brot() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Brot"), "B")
    }

    // Two significant words → two letters
    func test_twoSignificantWords_HähnchenBrust() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Hähnchen Brust"), "HB")
    }

    func test_twoSignificantWords_LachsFilet() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Lachs Filet"), "LF")
    }

    func test_twoSignificantWords_RoggenBrot() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Roggen Brot"), "RB")
    }

    // Stop-words are filtered
    func test_stopWordsFiltered_BioApfel() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Bio Apfel"), "A")
    }

    func test_stopWordsFiltered_BioVollfettJoghurt() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Bio Vollfett Joghurt"), "J")
    }

    func test_stopWordsFiltered_FettarmerJoghurt() {
        // "fettarmer" ≠ "fettarm" — not in stop-words
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Fettarmer Joghurt"), "FJ")
    }

    func test_stopWordsFiltered_ZuckerfreieLimo() {
        // "zuckerfreie" ≠ "zuckerfrei" — not in stop-words
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Zuckerfreie Limo"), "ZL")
    }

    func test_stopWordsFiltered_VeganBurger() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Vegan Burger"), "B")
    }

    func test_stopWordsFiltered_PremiumSchinken() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Premium Schinken"), "S")
    }

    func test_stopWordsFiltered_FrischGekochtSpaghetti() {
        // both "frisch" + "gekocht" filter out
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Frisch Gekocht Spaghetti"), "S")
    }

    // All-stop-words → fallback dot
    func test_allStopWords_Bio() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Bio"), "·")
    }

    func test_allStopWords_bio_lowercase() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "bio"), "·")
    }

    func test_allStopWords_BIO_uppercase() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "BIO"), "·")
    }

    func test_allStopWords_BioPremiumOriginal() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Bio Premium Original"), "·")
    }

    func test_allStopWords_FrischVegan() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Frisch Vegan"), "·")
    }

    // Empty / no-letter input → fallback dot
    func test_emptyInput() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: ""), "·")
    }

    func test_whitespaceOnlyInput() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "   "), "·")
    }

    func test_digitsOnlyInput() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "123"), "·")
    }

    func test_punctuationOnlyInput() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "!@#"), "·")
    }

    func test_hyphensOnlyInput() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "--"), "·")
    }

    // Non-letter chars are separators
    func test_hyphenSeparatorWithStopWordFiltering() {
        // "vollfett" filtered, "Joghurt" kept
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Vollfett-Joghurt"), "J")
    }

    func test_digitsAsSeparators() {
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Apfel123Saft"), "AS")
    }

    // Custom stopWords parameter works
    func test_customStopWords_filtersProvidedWord() {
        let custom: Set<String> = ["banana"]
        XCTAssertEqual(
            FoodThumbnail.smartInitial(for: "Banana Bread", stopWords: custom),
            "B"
        )
    }

    func test_customStopWords_defaultDoesNotFilterBanana() {
        // With default stop-words, neither word is filtered.
        XCTAssertEqual(FoodThumbnail.smartInitial(for: "Banana Bread"), "BB")
    }
}

// MARK: - MealType.suggestedForCurrentTime

final class MealTypeTimeTests: XCTestCase {
    private func date(hour: Int) -> Date {
        var components = DateComponents()
        components.year = 2025
        components.month = 5
        components.day = 13
        components.hour = hour
        components.minute = 0
        return Calendar.current.date(from: components)!
    }

    func test_breakfast_for_hours_5_through_10() {
        for h in 5...10 {
            XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: h)), .breakfast, "hour \(h) should be breakfast")
        }
    }

    func test_lunch_for_hours_11_through_14() {
        for h in 11...14 {
            XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: h)), .lunch, "hour \(h) should be lunch")
        }
    }

    func test_snack_for_hours_15_through_17() {
        for h in 15...17 {
            XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: h)), .snack, "hour \(h) should be snack")
        }
    }

    func test_dinner_for_hours_18_through_21() {
        for h in 18...21 {
            XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: h)), .dinner, "hour \(h) should be dinner")
        }
    }

    func test_late_evening_and_night_are_snacks() {
        for h in [22, 23, 0, 1, 2, 3, 4] {
            XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: h)), .snack, "hour \(h) should be snack")
        }
    }

    func test_boundary_transitions() {
        // Spot-checks at the exact boundaries for clarity
        XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: 10)), .breakfast)
        XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: 11)), .lunch)
        XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: 14)), .lunch)
        XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: 15)), .snack)
        XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: 17)), .snack)
        XCTAssertEqual(MealType.suggestedForCurrentTime(date(hour: 18)), .dinner)
    }
}
