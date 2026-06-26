import XCTest
@testable import GabrielFuel

final class FoodSearchRankerTests: XCTestCase {
    private func cand(_ name: String, _ source: RankableCandidate.Source,
                      nova: Int? = nil, generic: Bool = false,
                      scans: Int? = nil, completeness: Double? = nil,
                      favorite: Bool = false) -> RankableCandidate {
        RankableCandidate(name: name, source: source, isFavorite: favorite,
                          isRecent: false, novaGroup: nova, isGenericCategory: generic,
                          uniqueScansN: scans, completeness: completeness)
    }

    /// The generic staple must outscore every branded/processed decoy for each query.
    func test_generic_staple_wins_golden_queries() {
        let cases: [(String, RankableCandidate, [RankableCandidate])] = [
            ("Banane", cand("Banane", .generic, nova: 1, generic: true),
             [cand("Chiquita Banane", .off, nova: 1, scans: 800),
              cand("Bananenchips", .off, nova: 4, scans: 1200),
              cand("Bananenbrot", .off, nova: 3, scans: 200)]),
            ("Apfel", cand("Apfel", .generic, nova: 1, generic: true),
             [cand("Apfelmus", .off, nova: 3, scans: 500),
              cand("Apfelsaft", .off, nova: 4, scans: 900)]),
            ("Ei", cand("Ei", .generic, nova: 1, generic: true),
             [cand("Eiscreme", .off, nova: 4, scans: 600),
              cand("Eier Ravioli", .off, nova: 4, scans: 300)]),
            ("Haferflocken", cand("Haferflocken", .generic, nova: 1, generic: true),
             [cand("Haferflocken Schoko Riegel", .off, nova: 4, scans: 1500)]),
        ]
        for (query, winner, decoys) in cases {
            let ws = FoodSearchRanker.score(query: query, candidate: winner)
            for d in decoys {
                XCTAssertGreaterThan(ws, FoodSearchRanker.score(query: query, candidate: d),
                    "'\(winner.name)' should beat '\(d.name)' for query '\(query)'")
            }
        }
    }

    /// Multi-word query: a candidate containing ALL query tokens must hit the
    /// "all-tokens" tier and outscore one that shares only a partial token (B2).
    func test_multiword_query_all_tokens_present_ranks_above_partial() {
        let full = cand("Protein Pudding Schoko", .generic, nova: 1, generic: true)
        let partial = cand("Schoko Riegel", .off, nova: 4, scans: 500)
        let q = "protein pudding"
        XCTAssertGreaterThan(FoodSearchRanker.score(query: q, candidate: full),
                             FoodSearchRanker.score(query: q, candidate: partial))
    }

    func test_favorite_local_outranks_unrelated_brand() {
        let fav = cand("Magerquark", .local, generic: false, favorite: true)
        let brand = cand("Quark Dessert Vanille", .off, nova: 4, scans: 2000)
        XCTAssertGreaterThan(FoodSearchRanker.score(query: "Magerquark", candidate: fav),
                             FoodSearchRanker.score(query: "Magerquark", candidate: brand))
    }

    func test_rank_sorts_descending_and_is_stable_for_ties() {
        let items = [cand("Banane", .off), cand("Banane", .generic, nova: 1, generic: true)]
        let ranked = FoodSearchRanker.rank(query: "Banane", items: items, name: { $0.name }, candidate: { $0 })
        XCTAssertEqual(ranked.first?.source, .generic)
    }
}

// MARK: - Frequency+recency scoring of recent log history.

extension FoodSearchRankerTests {
    /// Builds a FoodItem with a stable name; identity is the auto-generated id.
    private func item(_ name: String) -> FoodItem {
        FoodItem(name: name, caloriesPer100: 100)
    }

    /// Builds a LogEntry pointing at `food`, then back-dates its `createdAt`
    /// (the init hardcodes `createdAt = Date()`, so we override it afterward to
    /// control age — `createdAt` is a mutable @Model var).
    private func log(_ food: FoodItem, daysAgo: Double, now: Date = Date()) -> LogEntry {
        let e = LogEntry(foodItem: food, foodName: food.name, calories: 100, mealType: .snack)
        e.createdAt = now.addingTimeInterval(-daysAgo * 86_400)
        return e
    }

    func test_recentLogScores_empty_input_yields_empty_map() {
        XCTAssertTrue(FoodDatabaseViewModel.recentLogScores([], now: Date()).isEmpty)
    }

    func test_recentLogScores_more_logs_score_higher() {
        let now = Date()
        let staple = item("Magerquark")
        let oneoff = item("Tiramisu")
        // staple logged 5×, oneoff 1× — all within window, same age band.
        let entries = (0..<5).map { log(staple, daysAgo: Double($0) + 1, now: now) }
            + [log(oneoff, daysAgo: 1, now: now)]
        let scores = FoodDatabaseViewModel.recentLogScores(entries, now: now)
        XCTAssertNotNil(scores[staple.id])
        XCTAssertNotNil(scores[oneoff.id])
        XCTAssertGreaterThan(scores[staple.id]!, scores[oneoff.id]!,
                             "5× logged staple should outscore a 1× one-off")
    }

    func test_recentLogScores_more_recent_wins_among_equal_counts() {
        let now = Date()
        let fresh = item("Apfel")
        let stale = item("Birne")
        // Both logged exactly once; fresh today, stale near the window edge.
        let entries = [log(fresh, daysAgo: 0, now: now), log(stale, daysAgo: 13, now: now)]
        let scores = FoodDatabaseViewModel.recentLogScores(entries, now: now)
        XCTAssertGreaterThan(scores[fresh.id]!, scores[stale.id]!,
                             "Among equal counts, the more recently logged item scores higher")
    }

    func test_recentLogScores_ignores_entries_older_than_window() {
        let now = Date()
        let old = item("Haferflocken")
        let entries = [log(old, daysAgo: 20, now: now)]   // outside the 14-day window
        let scores = FoodDatabaseViewModel.recentLogScores(entries, now: now)
        XCTAssertNil(scores[old.id], "Entries older than the window must be ignored")
        XCTAssertTrue(scores.isEmpty)
    }

    func test_recentLogScores_skips_entries_with_no_foodItem() {
        let now = Date()
        let quickAdd = LogEntry(foodItem: nil, foodName: "Quick-Add", calories: 200, mealType: .snack)
        quickAdd.createdAt = now
        XCTAssertTrue(FoodDatabaseViewModel.recentLogScores([quickAdd], now: now).isEmpty)
    }

    func test_recentItems_sorted_by_score_then_updatedAt() {
        let staple = item("Magerquark")
        let oneoff = item("Tiramisu")
        // oneoff has the newer updatedAt, but staple has the higher score → staple first.
        let scores: [UUID: Double] = [staple.id: 10, oneoff.id: 1]
        let vm = FoodDatabaseViewModel()
        let ranked = vm.recentItems(from: [oneoff, staple], scores: scores)
        XCTAssertEqual(ranked.first?.id, staple.id)
    }

    func test_recentItems_falls_back_to_updatedAt_when_unscored() {
        let a = item("A")
        let b = item("B")
        b.updatedAt = a.updatedAt.addingTimeInterval(60)   // b is newer
        let vm = FoodDatabaseViewModel()
        let ranked = vm.recentItems(from: [a, b], scores: [:])
        XCTAssertEqual(ranked.first?.id, b.id, "With no scores, newer updatedAt wins")
    }

    func test_candidate_sets_isRecent_for_local_when_id_in_recentIds() {
        let f = item("Magerquark")
        let recent = FoodDatabaseViewModel.candidate(for: .local(f), favoriteIds: [], recentIds: [f.id])
        XCTAssertTrue(recent.isRecent)
        let notRecent = FoodDatabaseViewModel.candidate(for: .local(f), favoriteIds: [], recentIds: [])
        XCTAssertFalse(notRecent.isRecent)
    }
}

extension FoodSearchRankerTests {
    func test_merge_dedups_catalog_over_off_by_name() {
        let g = GenericFood(id: "core-banane", name: "Banane", kcal: 89, protein: 1.1, carbs: 20, fat: 0.3,
                            sugar: 12, fiber: 2.6, salt: 0, baseUnit: "g", category: "fruit",
                            defaultServingName: "Stück", defaultServingGrams: 120)
        let offDup = OFFProduct(name: "Banane", caloriesPer100g: 90, proteinPer100g: nil, carbsPer100g: nil,
                                fatPer100g: nil, servingSize: nil, imageURL: nil, barcode: nil, offId: "x")
        let offDistinct = OFFProduct(name: "Bananenchips", caloriesPer100g: 519, proteinPer100g: nil, carbsPer100g: nil,
                                     fatPer100g: nil, servingSize: nil, imageURL: nil, barcode: nil, offId: "y")
        let merged = FoodDatabaseViewModel.mergeRankDedup(
            query: "Banane", generic: [g], local: [], off: [offDup, offDistinct])
        XCTAssertEqual(merged.filter { $0.displayName == "Banane" }.count, 1)
        XCTAssertEqual(merged.first, .generic(g))
        XCTAssertTrue(merged.contains(.off(offDistinct)))
    }
}

// MARK: - RecipeSuggestionService.suggestion(for:from:filledSlots:)

final class ProactiveComboSuggestionTests: XCTestCase {
    private func combo(_ meal: MealType?, count: Int, ids: [UUID] = [UUID(), UUID()]) -> SuggestedCombo {
        SuggestedCombo(
            id: UUID(),
            foodItemIds: ids,
            foodNames: ids.map { _ in "Food" },
            count: count,
            lastSeen: Date(),
            typicalMeal: meal
        )
    }

    func test_suggestion_returns_top_count_combo_for_slot() {
        let low = combo(.breakfast, count: 3)
        let high = combo(.breakfast, count: 7)
        let other = combo(.lunch, count: 9)
        let result = RecipeSuggestionService.suggestion(
            for: .breakfast, from: [low, high, other], filledSlots: []
        )
        XCTAssertEqual(result, high)
        XCTAssertEqual(result?.count, 7)
    }

    func test_suggestion_returns_nil_when_slot_already_filled() {
        let c = combo(.breakfast, count: 5)
        let result = RecipeSuggestionService.suggestion(
            for: .breakfast, from: [c], filledSlots: [.breakfast]
        )
        XCTAssertNil(result)
    }

    func test_suggestion_returns_nil_when_no_combo_has_that_slot() {
        let lunch = combo(.lunch, count: 5)
        let dinner = combo(.dinner, count: 8)
        let result = RecipeSuggestionService.suggestion(
            for: .breakfast, from: [lunch, dinner], filledSlots: []
        )
        XCTAssertNil(result)
    }
}
