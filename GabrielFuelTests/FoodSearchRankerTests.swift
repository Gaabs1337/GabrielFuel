import XCTest
import SwiftData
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

    func test_recentItems_excludes_unlogged_items() {
        let a = item("A")
        let b = item("B")
        let vm = FoodDatabaseViewModel()
        let ranked = vm.recentItems(from: [a, b], scores: [:])
        XCTAssertTrue(ranked.isEmpty, "Imported or edited foods are not recent until actually logged")
    }

    func test_localSearchIndex_updatesAfterFoodRename() {
        let food = item("Topfen")
        let vm = FoodDatabaseViewModel()

        vm.searchText = "Topfen"
        vm.recomputeLocalFirst(localItems: [food])
        XCTAssertTrue(vm.results.contains { result in
            if case .local(let item) = result { return item.id == food.id }
            return false
        }, "The initial normalized local key must be searchable")

        food.name = "Magerjoghurt"
        vm.searchText = "Joghurt"
        vm.recomputeLocalFirst(localItems: [food])
        XCTAssertTrue(vm.results.contains { result in
            if case .local(let item) = result { return item.id == food.id }
            return false
        }, "The cached normalized name must refresh after an edit")

        vm.searchText = "Topfen"
        vm.recomputeLocalFirst(localItems: [food])
        XCTAssertFalse(vm.results.contains { result in
            if case .local(let item) = result { return item.id == food.id }
            return false
        }, "The stale pre-rename key must not remain searchable")
    }

    func test_recentLoggedEntries_keeps_newest_log_per_food() {
        let now = Date()
        let food = item("Skyr")
        let old = log(food, daysAgo: 2, now: now)
        old.servings = 1
        let newest = log(food, daysAgo: 0, now: now)
        newest.servings = 2

        let result = FoodDatabaseViewModel.recentLoggedEntries([old, newest])

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.id, newest.id)
        XCTAssertEqual(result.first?.servings, 2)
    }

    func test_recentLoggedEntries_keeps_distinct_quickAdds_repeatable() {
        let now = Date()
        let coffee = LogEntry(foodName: "Kaffee", calories: 25, mealType: .breakfast)
        coffee.createdAt = now
        let snack = LogEntry(foodName: "Snack geschätzt", calories: 300, mealType: .snack)
        snack.createdAt = now.addingTimeInterval(-60)

        let result = FoodDatabaseViewModel.recentLoggedEntries([snack, coffee])

        XCTAssertEqual(result.map(\.foodName), ["Kaffee", "Snack geschätzt"])
        XCTAssertTrue(result.allSatisfy { $0.foodItem == nil })
    }

    func test_recentLoggedEntries_respects_limit() {
        let entries = (0..<12).map { index -> LogEntry in
            let entry = LogEntry(foodName: "Quick \(index)", calories: Double(index + 1), mealType: .snack)
            entry.createdAt = Date().addingTimeInterval(Double(-index))
            return entry
        }

        XCTAssertEqual(FoodDatabaseViewModel.recentLoggedEntries(entries, limit: 5).count, 5)
        XCTAssertTrue(FoodDatabaseViewModel.recentLoggedEntries(entries, limit: 0).isEmpty)
    }

    func test_recentLoggedEntries_filtersMealBeforeDeduplication() {
        let food = item("Haferflocken")
        let breakfast = LogEntry(foodItem: food, foodName: food.name, calories: 300, mealType: .breakfast)
        breakfast.createdAt = Date().addingTimeInterval(-3_600)
        let newerDinner = LogEntry(foodItem: food, foodName: food.name, calories: 450, mealType: .dinner)
        newerDinner.createdAt = Date()

        let result = FoodDatabaseViewModel.recentLoggedEntries(
            [newerDinner, breakfast],
            mealType: .breakfast,
            limit: 50
        )

        XCTAssertEqual(result.map(\.id), [breakfast.id])
    }

    func test_mostRecentMeal_usesLastAvailableDayNotOnlyYesterday() {
        let calendar = Calendar(identifier: .gregorian)
        let target = calendar.startOfDay(for: Date())
        let sourceDay = calendar.date(byAdding: .day, value: -2, to: target)!
        let breakfast = LogEntry(
            foodName: "Skyr",
            calories: 150,
            mealType: .breakfast,
            date: sourceDay
        )
        let older = LogEntry(
            foodName: "Banane",
            calories: 100,
            mealType: .breakfast,
            date: calendar.date(byAdding: .day, value: -5, to: target)!
        )

        let snapshot = FoodDatabaseViewModel.mostRecentMeal(
            before: target,
            mealType: .breakfast,
            from: [older, breakfast],
            calendar: calendar
        )

        XCTAssertNotNil(snapshot)
        XCTAssertTrue(calendar.isDate(snapshot!.sourceDate, inSameDayAs: sourceDay))
        XCTAssertEqual(snapshot!.entries.map(\.foodName), ["Skyr"])
    }

    func test_foodSuggestions_areMealSpecificAndNeedDistinctDays() {
        let calendar = Calendar(identifier: .gregorian)
        let target = calendar.startOfDay(for: Date())
        let breakfastFood = item("Haferflocken")
        let dinnerFood = item("Reis")
        var entries: [LogEntry] = []
        for daysAgo in [1, 2] {
            entries.append(LogEntry(
                foodItem: breakfastFood,
                foodName: breakfastFood.name,
                calories: 300,
                mealType: .breakfast,
                date: calendar.date(byAdding: .day, value: -daysAgo, to: target)!
            ))
        }
        for daysAgo in [1, 2, 3] {
            entries.append(LogEntry(
                foodItem: dinnerFood,
                foodName: dinnerFood.name,
                calories: 350,
                mealType: .dinner,
                date: calendar.date(byAdding: .day, value: -daysAgo, to: target)!
            ))
        }

        let suggestions = FoodDatabaseViewModel.foodSuggestions(
            for: .breakfast,
            on: target,
            from: entries,
            calendar: calendar
        )

        XCTAssertEqual(suggestions.map(\.entry.foodName), ["Haferflocken"])
        XCTAssertEqual(suggestions.first?.distinctDays, 2)
    }

    @MainActor
    func test_mealSpecificPortionMemoryWinsOverNewerOtherMeal() throws {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let food = FoodItem(name: "Haferflocken", caloriesPer100: 370)
        context.insert(food)
        let breakfast = LogEntry(
            foodItem: food, foodName: food.name, servings: 80,
            servingLabel: "g", calories: 296, mealType: .breakfast
        )
        breakfast.createdAt = Date().addingTimeInterval(-3_600)
        let dinner = LogEntry(
            foodItem: food, foodName: food.name, servings: 200,
            servingLabel: "g", calories: 740, mealType: .dinner
        )
        dinner.createdAt = Date()
        context.insert(breakfast)
        context.insert(dinner)
        try context.save()

        let remembered = FoodLogger.mostRecentEntry(
            for: food,
            mealType: .breakfast,
            in: context
        )

        XCTAssertEqual(remembered?.id, breakfast.id)
        XCTAssertEqual(remembered?.servings, 80)
    }

    @MainActor
    func test_logBatchAndUndoTouchOnlyCreatedEntries() throws {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let existing = LogEntry(foodName: "Bestehend", calories: 50, mealType: .snack)
        context.insert(existing)
        try context.save()
        let drafts = [
            FoodLogDraft(
                foodName: "Skyr", servings: 250, servingLabel: "g", calories: 158,
                protein: 27, carbs: 10, fat: 0.5, mealType: .breakfast, date: Date()
            ),
            FoodLogDraft(
                foodName: "Banane", servings: 1, servingLabel: "Stück", calories: 105,
                protein: 1, carbs: 27, fat: 0.3, mealType: .breakfast, date: Date()
            )
        ]

        let created = FoodLogger.logBatch(
            drafts,
            context: context,
            healthKit: HealthKitService(),
            settings: nil
        )
        XCTAssertEqual(created.count, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<LogEntry>()).count, 3)

        FoodLogger.delete(
            created,
            context: context,
            healthKit: HealthKitService(),
            settings: nil
        )
        let remaining = try context.fetch(FetchDescriptor<LogEntry>())
        XCTAssertEqual(remaining.map(\.id), [existing.id])
    }

    @MainActor
    func test_repeatLog_copiesExactHistoricalSnapshotIntoSelectedSlot() throws {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        let context = ModelContext(container)
        let food = FoodItem(name: "Lachs", caloriesPer100: 208)
        context.insert(food)
        let source = LogEntry(
            foodItem: food,
            foodName: "Lachs",
            servings: 1.5,
            servingLabel: "Filet",
            calories: 390,
            protein: 37,
            carbs: 0,
            fat: 24,
            mealType: .dinner
        )
        context.insert(source)
        try context.save()
        let targetDate = Calendar.current.date(byAdding: .day, value: -2, to: Date())!

        guard let repeated = FoodLogger.repeatLog(
            source,
            mealType: .breakfast,
            date: targetDate,
            context: context,
            healthKit: HealthKitService(),
            settings: nil
        ) else {
            XCTFail("Repeating a valid log should save a new entry")
            return
        }

        XCTAssertNotEqual(repeated.id, source.id)
        XCTAssertEqual(repeated.foodItem?.id, food.id)
        XCTAssertEqual(repeated.foodName, source.foodName)
        XCTAssertEqual(repeated.servings, 1.5, accuracy: 0.001)
        XCTAssertEqual(repeated.servingLabel, "Filet")
        XCTAssertEqual(repeated.calories, 390, accuracy: 0.001)
        XCTAssertEqual(repeated.protein ?? 0, 37, accuracy: 0.001)
        XCTAssertEqual(repeated.fat ?? 0, 24, accuracy: 0.001)
        XCTAssertEqual(repeated.mealType, .breakfast)
        XCTAssertTrue(Calendar.current.isDate(repeated.date, inSameDayAs: targetDate))
        XCTAssertEqual(try context.fetch(FetchDescriptor<LogEntry>()).count, 2)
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

    func test_merge_keeps_distinct_products_with_the_same_name() {
        let first = FoodItem(name: "Protein Pudding", caloriesPer100: 80, barcode: "11111111")
        let second = FoodItem(name: "Protein Pudding", caloriesPer100: 120, barcode: "22222222")
        let remote = OFFProduct(name: "Protein Pudding", caloriesPer100g: 95,
                                proteinPer100g: 10, carbsPer100g: 6, fatPer100g: 2,
                                servingSize: nil, imageURL: nil, barcode: "33333333", offId: "33333333")
        let results = FoodDatabaseViewModel.mergeRankDedup(
            query: "Protein Pudding", generic: [], local: [first, second], off: [remote]
        )
        XCTAssertEqual(results.count, 3)
    }

    func test_merge_prefers_local_product_with_the_same_barcode() {
        let local = FoodItem(name: "Skyr", caloriesPer100: 60, barcode: "12345678")
        let remote = OFFProduct(name: "Skyr", caloriesPer100g: 60,
                                proteinPer100g: 10, carbsPer100g: 4, fatPer100g: 0,
                                servingSize: nil, imageURL: nil, barcode: "12345678", offId: "12345678")
        let results = FoodDatabaseViewModel.mergeRankDedup(
            query: "Skyr", generic: [], local: [local], off: [remote]
        )
        XCTAssertEqual(results, [.local(local)])
    }

    @MainActor
    func test_reimportedOFFProduct_refreshesCorrectedNutrition() throws {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let existing = FoodItem(
            name: "Lidl Whey",
            caloriesPer100: 999,
            proteinPer100: 1,
            carbsPer100: 80,
            fatPer100: 70,
            barcode: "1234567890123",
            openFoodFactsId: "1234567890123",
            source: .openFoodFacts
        )
        context.insert(existing)
        try context.save()

        let corrected = OFFProduct(
            name: "Whey Protein",
            caloriesPer100g: 378,
            proteinPer100g: 76,
            carbsPer100g: 8,
            fatPer100g: 4.5,
            sugarPer100g: 5,
            fiberPer100g: 1,
            saltPer100g: 0.5,
            servingSize: "30 g",
            imageURL: "https://images.example/whey.jpg",
            barcode: "1234567890123",
            offId: "1234567890123"
        )

        let result = FoodDatabaseViewModel().createFoodItem(from: corrected, context: context)

        XCTAssertEqual(result.id, existing.id)
        XCTAssertEqual(existing.caloriesPer100, 378, accuracy: 0.001)
        XCTAssertEqual(existing.proteinPer100 ?? 0, 76, accuracy: 0.001)
        XCTAssertEqual(existing.carbsPer100 ?? 0, 8, accuracy: 0.001)
        XCTAssertEqual(existing.fatPer100 ?? 0, 4.5, accuracy: 0.001)
        XCTAssertEqual(existing.sugarPer100 ?? 0, 5, accuracy: 0.001)
        XCTAssertTrue(existing.servingOptions.contains {
            $0.name == "Portion" && abs($0.gramEquivalent - 30) < 0.01
        })
    }

    @MainActor
    func test_OFFRefresh_preservesManualBarcodeFood() throws {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let manual = FoodItem(
            name: "Eigene Korrektur",
            caloriesPer100: 401,
            proteinPer100: 81,
            barcode: "9876543210987",
            source: .manual
        )
        context.insert(manual)
        try context.save()
        let remote = OFFProduct(
            name: "Remote Product",
            caloriesPer100g: 250,
            proteinPer100g: 10,
            carbsPer100g: 20,
            fatPer100g: 5,
            servingSize: nil,
            imageURL: nil,
            barcode: "9876543210987",
            offId: "9876543210987"
        )

        _ = FoodDatabaseViewModel().createFoodItem(from: remote, context: context)

        XCTAssertEqual(manual.caloriesPer100, 401, accuracy: 0.001)
        XCTAssertEqual(manual.proteinPer100 ?? 0, 81, accuracy: 0.001)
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

    @MainActor
    func test_savedMealListingAFoodTwice_isNotSuggestedAgain() throws {
        let container = try ModelContainer(
            for: FoodItem.self, LogEntry.self, Recipe.self, RecipeIngredient.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let oats = FoodItem(name: "Haferflocken", caloriesPer100: 370)
        let milk = FoodItem(name: "Milch", caloriesPer100: 64)
        let recipe = Recipe(name: "Frühstück")
        [oats, milk].forEach(context.insert)
        context.insert(recipe)
        recipe.ingredients = [oats, milk, milk].map { RecipeIngredient(foodItem: $0, foodName: $0.name, calories: 100) }
        try context.save()

        let ids = [oats.id, milk.id].sorted { $0.uuidString < $1.uuidString }
        let suggestion = combo(.breakfast, count: 5, ids: ids)
        XCTAssertEqual(RecipeSuggestionService.excludingExistingRecipes([suggestion], recipes: [recipe]), [])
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
