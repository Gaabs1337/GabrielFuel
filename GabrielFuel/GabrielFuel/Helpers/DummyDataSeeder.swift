#if DEBUG
import Foundation
import SwiftData

/// DEBUG-only helper. Seeds a realistic snapshot of food entries, weight history,
/// food items, and settings so the UI can be reviewed without manual entry.
/// Idempotent: only runs if no `LogEntry` rows exist yet.
///
/// **Build-config behaviour:**
/// Active only in DEBUG builds. The `#if DEBUG` gate excludes the file from
/// Release entirely, so it does not ship in App Store / TestFlight binaries.
/// Both Simulator-Release and TestFlight-Release builds therefore skip the
/// seeder and start from a true empty state.
///
/// If you want seeded data in a TestFlight build for QA/designers, change the
/// gate to a launch-arg check (`ProcessInfo.processInfo.arguments.contains("--seed-demo")`)
/// instead of `#if DEBUG` and pass the arg in the Run scheme. The trade-off is
/// less safety (a wrong launch arg can leak demo data into a real install) for
/// more flexibility — see commit history for the original Stage 10 discussion.
enum DummyDataSeeder {

    static func seedIfEmpty(context: ModelContext) {
        // Skip if data already exists
        let descriptor = FetchDescriptor<LogEntry>()
        let existing = (try? context.fetchCount(descriptor)) ?? 0
        guard existing == 0 else { return }

        // Seed / update UserSettings (singleton)
        let settingsFetch = FetchDescriptor<UserSettings>()
        let settings: UserSettings
        if let existingSettings = (try? context.fetch(settingsFetch))?.first {
            settings = existingSettings
        } else {
            settings = UserSettings()
            context.insert(settings)
        }
        settings.dailyCalorieGoal = 2200
        settings.proteinGoal = 165
        settings.carbsGoal = 240
        settings.fatGoal = 75
        settings.hasSeenOnboarding = true // skip onboarding for demo

        // Seed 3 FoodItems
        let items: [(name: String, kcal: Double, p: Double, c: Double, f: Double, favorite: Bool)] = [
            ("Bio Apfel", 95, 0.5, 25, 0.3, true),
            ("Hähnchen Brust", 165, 31, 0, 3.6, false),
            ("Vollkorn Brot", 247, 13, 41, 3.4, false),
        ]
        var foodItems: [FoodItem] = []
        for item in items {
            let f = FoodItem(
                name: item.name,
                caloriesPerServing: item.kcal,
                servingSize: 100,
                servingUnit: "g",
                proteinPerServing: item.p,
                carbsPerServing: item.c,
                fatPerServing: item.f,
                isFavorite: item.favorite
            )
            context.insert(f)
            foodItems.append(f)
        }

        // Seed LogEntries: ~14 entries spread over last 5 days, across meal slots
        let calendar = Calendar.current
        let now = Date()
        let entries: [(daysAgo: Int, meal: MealType, item: Int, servings: Double)] = [
            // Today
            (0, .breakfast, 0, 1.5),     // Apfel
            (0, .breakfast, 2, 1.0),     // Brot
            (0, .lunch,     1, 1.5),     // Hähnchen
            // Yesterday
            (1, .breakfast, 2, 1.0),
            (1, .lunch,     1, 1.0),
            (1, .dinner,    1, 2.0),
            (1, .snack,     0, 1.0),
            // 2 days ago
            (2, .breakfast, 0, 1.0),
            (2, .lunch,     2, 1.0),
            (2, .dinner,    1, 1.5),
            // 3 days ago
            (3, .breakfast, 2, 1.0),
            (3, .dinner,    1, 1.5),
            // 4 days ago
            (4, .lunch,     1, 1.0),
            (4, .dinner,    0, 2.0),
        ]
        for e in entries {
            guard let date = calendar.date(byAdding: .day, value: -e.daysAgo, to: now) else { continue }
            let item = foodItems[e.item]
            let log = LogEntry(
                foodItem: item,
                foodName: item.name,
                servings: e.servings,
                calories: item.caloriesPerServing * e.servings,
                protein: (item.proteinPerServing ?? 0) * e.servings,
                carbs: (item.carbsPerServing ?? 0) * e.servings,
                fat: (item.fatPerServing ?? 0) * e.servings,
                mealType: e.meal,
                date: date
            )
            context.insert(log)
        }

        // Seed WeightEntries with a -0.3 kg/week trend (last 14 days)
        let weights: [(daysAgo: Int, kg: Double)] = [
            (0,  83.5),
            (3,  83.8),
            (6,  84.1),
            (9,  84.3),
            (14, 84.8),
        ]
        for w in weights {
            guard let date = calendar.date(byAdding: .day, value: -w.daysAgo, to: now) else { continue }
            let entry = WeightEntry(weight: w.kg, date: date)
            context.insert(entry)
        }

        try? context.save()
        print("[DummyDataSeeder] Seeded \(entries.count) LogEntries, \(weights.count) WeightEntries, \(items.count) FoodItems")
    }
}
#endif
