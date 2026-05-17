#if DEBUG
import Foundation
import SwiftData

/// DEBUG-only helper. Seeds 90 days of realistic logging history so every Stats
/// surface and the smart-recipe suggestions tab have data to display in the
/// Simulator without manual entry.
/// Idempotent: only runs if no `LogEntry` rows exist yet.
///
/// **Build-config behaviour:**
/// Active only in DEBUG builds. The `#if DEBUG` gate excludes the file from
/// Release entirely, so it does not ship in App Store / TestFlight binaries.
/// Both Simulator-Release and TestFlight-Release builds therefore skip the
/// seeder and start from a true empty state.
///
/// **What it seeds (in order):**
/// 1. UserSettings — goals, demographics, adaptive mode ON, goal=cut at -0.5kg/wk
/// 2. ~20 FoodItems covering breakfast/lunch/dinner/snack
/// 3. ~90 days of LogEntries with a deliberate recurring breakfast (Haferflocken
///    + Banane + Vollmilch) on 5 of the last 10 days so RecipeSuggestionService
///    has something to surface
/// 4. WeightEntries every 3 days with a downward trend + realistic noise
/// 5. 12 WeeklyCheckin snapshots so the TDEE-history chart has points
enum DummyDataSeeder {

    static func seedIfEmpty(context: ModelContext) {
        let descriptor = FetchDescriptor<LogEntry>()
        let existing = (try? context.fetchCount(descriptor)) ?? 0
        guard existing == 0 else { return }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        let settings = seedSettings(context: context)
        let foods = seedFoodItems(context: context)
        seedLogEntries(context: context, foods: foods, today: today, calendar: calendar)
        seedWeights(context: context, today: today, calendar: calendar)
        seedWeeklyCheckins(context: context, settings: settings, today: today, calendar: calendar)

        try? context.save()
        print("[DummyDataSeeder] Seeded 90 days of demo data")
    }

    // MARK: - Settings

    private static func seedSettings(context: ModelContext) -> UserSettings {
        let fetch = FetchDescriptor<UserSettings>()
        let settings: UserSettings
        if let existing = (try? context.fetch(fetch))?.first {
            settings = existing
        } else {
            settings = UserSettings()
            context.insert(settings)
        }
        settings.dailyCalorieGoal = 2200
        settings.proteinGoal = 165
        settings.carbsGoal = 240
        settings.fatGoal = 75
        settings.hasSeenOnboarding = true
        // Demographics so the onboarding-derived calorie math has inputs even
        // though we skip the flow.
        settings.sex = .male
        settings.birthYear = 1995
        settings.heightCm = 180
        // Adaptive mode ON so TDEEHistoryCard / ForecastCard / CheckinCard
        // surfaces are visible in the Simulator. The seeded WeeklyCheckin
        // records below give the chart its data.
        settings.adaptiveModeEnabled = true
        settings.goalMode = .cut
        settings.weeklyRateKg = -0.5
        settings.targetWeightKg = 78
        settings.initialTDEE = 2400
        settings.tdeeSource = .userData
        settings.tdeeLastRecalibratedAt = Date()
        return settings
    }

    // MARK: - Food items

    private struct SeedFood {
        let name: String
        let kcal: Double
        let p: Double
        let c: Double
        let f: Double
        let servingSize: Double
        let servingUnit: String
        let favorite: Bool
    }

    /// Indexes into the returned array. Keeping the ranges as named constants
    /// makes the meal-bucket selection in `seedLogEntries` self-documenting.
    private enum FoodIndex {
        static let breakfast = 0..<7    // 0..6
        static let lunch     = 7..<12   // 7..11
        static let dinner    = 12..<16  // 12..15
        static let snack     = 16..<20  // 16..19
    }

    private static func seedFoodItems(context: ModelContext) -> [FoodItem] {
        // Per-serving values are realistic per-100g (or per-explicit-portion)
        // figures pulled from common nutrition tables. They don't have to be
        // pharmacy-accurate — the goal is to look believable in the UI.
        let seeds: [SeedFood] = [
            // Breakfast
            SeedFood(name: "Haferflocken", kcal: 152, p: 5.4, c: 27.0, f: 2.6, servingSize: 40, servingUnit: "g", favorite: true),
            SeedFood(name: "Banane",       kcal: 89,  p: 1.1, c: 23.0, f: 0.3, servingSize: 100, servingUnit: "g", favorite: false),
            SeedFood(name: "Vollmilch",    kcal: 65,  p: 3.4, c: 4.8,  f: 3.6, servingSize: 100, servingUnit: "ml", favorite: false),
            SeedFood(name: "Vollkornbrot", kcal: 247, p: 13.0, c: 41.0, f: 3.4, servingSize: 100, servingUnit: "g", favorite: false),
            SeedFood(name: "Joghurt",      kcal: 79,  p: 5.4, c: 5.7,  f: 4.2, servingSize: 150, servingUnit: "g", favorite: false),
            SeedFood(name: "Ei gekocht",   kcal: 78,  p: 6.3, c: 0.6,  f: 5.3, servingSize: 50, servingUnit: "g", favorite: true),
            SeedFood(name: "Erdnussbutter", kcal: 188, p: 7.7, c: 6.7, f: 16.0, servingSize: 30, servingUnit: "g", favorite: false),
            // Lunch
            SeedFood(name: "Hähnchenbrust", kcal: 165, p: 31.0, c: 0.0, f: 3.6, servingSize: 100, servingUnit: "g", favorite: true),
            SeedFood(name: "Reis gekocht", kcal: 130, p: 2.7, c: 28.0, f: 0.3, servingSize: 100, servingUnit: "g", favorite: false),
            SeedFood(name: "Brokkoli",     kcal: 34,  p: 2.8, c: 7.0,  f: 0.4, servingSize: 100, servingUnit: "g", favorite: false),
            SeedFood(name: "Olivenöl",     kcal: 884, p: 0.0, c: 0.0,  f: 100.0, servingSize: 10, servingUnit: "ml", favorite: false),
            SeedFood(name: "Avocado",      kcal: 160, p: 2.0, c: 9.0,  f: 15.0, servingSize: 100, servingUnit: "g", favorite: false),
            // Dinner
            SeedFood(name: "Lachs",        kcal: 208, p: 20.0, c: 0.0, f: 13.0, servingSize: 100, servingUnit: "g", favorite: false),
            SeedFood(name: "Kartoffeln",   kcal: 77,  p: 2.0, c: 17.0, f: 0.1, servingSize: 100, servingUnit: "g", favorite: false),
            SeedFood(name: "Pasta gekocht", kcal: 158, p: 5.8, c: 31.0, f: 0.9, servingSize: 100, servingUnit: "g", favorite: false),
            SeedFood(name: "Tomatensoße",  kcal: 32,  p: 1.6, c: 7.0,  f: 0.2, servingSize: 100, servingUnit: "g", favorite: false),
            // Snacks
            SeedFood(name: "Apfel",        kcal: 52,  p: 0.3, c: 14.0, f: 0.2, servingSize: 100, servingUnit: "g", favorite: true),
            SeedFood(name: "Mandeln",      kcal: 579, p: 21.0, c: 22.0, f: 50.0, servingSize: 30, servingUnit: "g", favorite: false),
            SeedFood(name: "Schoko-Riegel", kcal: 535, p: 7.0, c: 60.0, f: 30.0, servingSize: 30, servingUnit: "g", favorite: false),
            SeedFood(name: "Kaffee schwarz", kcal: 2, p: 0.1, c: 0.0,  f: 0.0, servingSize: 100, servingUnit: "ml", favorite: true),
        ]

        var items: [FoodItem] = []
        for s in seeds {
            let f = FoodItem(
                name: s.name,
                caloriesPerServing: s.kcal,
                servingSize: s.servingSize,
                servingUnit: s.servingUnit,
                proteinPerServing: s.p,
                carbsPerServing: s.c,
                fatPerServing: s.f,
                isFavorite: s.favorite
            )
            context.insert(f)
            items.append(f)
        }
        return items
    }

    // MARK: - Log entries

    private static func seedLogEntries(
        context: ModelContext,
        foods: [FoodItem],
        today: Date,
        calendar: Calendar
    ) {
        // The recurring breakfast combo we want RecipeSuggestionService to pick
        // up — Haferflocken + Banane + Vollmilch on 5 of the last 10 days.
        let smartSuggestDays: Set<Int> = [0, 2, 4, 6, 8]

        for daysAgo in 0..<90 {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }

            // Skip the day entirely roughly 1 in 14 (~7% missed days for an
            // honest-looking adherence percentage)
            if daysAgo > 0 && daysAgo % 14 == 0 { continue }

            seedBreakfast(context: context, foods: foods, day: day, daysAgo: daysAgo, forceCombo: smartSuggestDays.contains(daysAgo))
            // Skip lunch every ~9th day for variety
            if daysAgo % 9 != 4 {
                seedLunch(context: context, foods: foods, day: day, daysAgo: daysAgo)
            }
            // Skip dinner every ~11th day
            if daysAgo % 11 != 6 {
                seedDinner(context: context, foods: foods, day: day, daysAgo: daysAgo)
            }
            // Snack about 60% of days
            if daysAgo % 5 != 0 {
                seedSnack(context: context, foods: foods, day: day, daysAgo: daysAgo)
            }
        }
    }

    private static func seedBreakfast(context: ModelContext, foods: [FoodItem], day: Date, daysAgo: Int, forceCombo: Bool) {
        if forceCombo {
            // Haferflocken + Banane + Vollmilch — the combo we want
            // smart-suggest to surface.
            insertEntry(context: context, item: foods[0], servings: 1.5, meal: .breakfast, date: day)
            insertEntry(context: context, item: foods[1], servings: 1.0, meal: .breakfast, date: day)
            insertEntry(context: context, item: foods[2], servings: 2.0, meal: .breakfast, date: day)
            return
        }
        // Two-item rotating breakfast
        let pick1 = foods[FoodIndex.breakfast.lowerBound + (daysAgo % FoodIndex.breakfast.count)]
        let pick2 = foods[FoodIndex.breakfast.lowerBound + ((daysAgo + 3) % FoodIndex.breakfast.count)]
        insertEntry(context: context, item: pick1, servings: 1.0 + Double(daysAgo % 3) * 0.25, meal: .breakfast, date: day)
        if pick1 !== pick2 {
            insertEntry(context: context, item: pick2, servings: 1.0, meal: .breakfast, date: day)
        }
    }

    private static func seedLunch(context: ModelContext, foods: [FoodItem], day: Date, daysAgo: Int) {
        let protein = foods[FoodIndex.lunch.lowerBound + (daysAgo % FoodIndex.lunch.count)]
        let side    = foods[FoodIndex.lunch.lowerBound + ((daysAgo + 2) % FoodIndex.lunch.count)]
        insertEntry(context: context, item: protein, servings: 1.5, meal: .lunch, date: day)
        if protein !== side {
            insertEntry(context: context, item: side, servings: 1.0, meal: .lunch, date: day)
        }
    }

    private static func seedDinner(context: ModelContext, foods: [FoodItem], day: Date, daysAgo: Int) {
        let main = foods[FoodIndex.dinner.lowerBound + (daysAgo % FoodIndex.dinner.count)]
        let side = foods[FoodIndex.dinner.lowerBound + ((daysAgo + 1) % FoodIndex.dinner.count)]
        insertEntry(context: context, item: main, servings: 1.5, meal: .dinner, date: day)
        if main !== side {
            insertEntry(context: context, item: side, servings: 1.0, meal: .dinner, date: day)
        }
    }

    private static func seedSnack(context: ModelContext, foods: [FoodItem], day: Date, daysAgo: Int) {
        let snack = foods[FoodIndex.snack.lowerBound + (daysAgo % FoodIndex.snack.count)]
        insertEntry(context: context, item: snack, servings: 1.0, meal: .snack, date: day)
    }

    private static func insertEntry(context: ModelContext, item: FoodItem, servings: Double, meal: MealType, date: Date) {
        let entry = LogEntry(
            foodItem: item,
            foodName: item.name,
            servings: servings,
            calories: item.caloriesPerServing * servings,
            protein: (item.proteinPerServing ?? 0) * servings,
            carbs: (item.carbsPerServing ?? 0) * servings,
            fat: (item.fatPerServing ?? 0) * servings,
            mealType: meal,
            date: date
        )
        context.insert(entry)
        // Override the auto-assigned createdAt (= Date() at seed time) with a
        // realistic meal-time offset on the entry's day, so the
        // EatingTimePatternCard histogram shows the four expected lunch/
        // breakfast/dinner/snack peaks instead of one giant spike at the
        // moment the seeder ran.
        let hour: Int
        switch meal {
        case .breakfast: hour = 8
        case .lunch:     hour = 12
        case .snack:     hour = 15
        case .dinner:    hour = 19
        }
        let pseudoMinute = (Int(servings * 100) + Int(item.caloriesPerServing.rounded())) % 50
        if let createdAt = Calendar.current.date(bySettingHour: hour, minute: pseudoMinute, second: 0, of: date) {
            entry.createdAt = createdAt
        }
    }

    // MARK: - Weight

    private static func seedWeights(context: ModelContext, today: Date, calendar: Calendar) {
        // 90 → 0 days ago, mapping to ~86kg → 83kg (≈ -0.27 kg/wk) plus small
        // sinusoidal noise so the chart looks alive instead of perfectly linear.
        for daysAgo in stride(from: 0, through: 87, by: 3) {
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let progress = Double(daysAgo) / 90.0          // 0..1 (today..oldest)
            let trend = 83.0 + progress * 3.0              // 83 today → 86 90 days ago
            let noise = sin(Double(daysAgo) * 0.45) * 0.35
            let weight = trend + noise
            context.insert(WeightEntry(weight: weight, date: date))
        }
    }

    // MARK: - Weekly check-ins (TDEE history)

    /// 12 weekly check-ins (~Sundays) so TDEEHistoryCard has line-chart points
    /// covering the same 90-day window as the rest of the data.
    private static func seedWeeklyCheckins(
        context: ModelContext,
        settings: UserSettings,
        today: Date,
        calendar: Calendar
    ) {
        for week in 0..<12 {
            // Anchor each check-in at the Sunday `week`*7 days ago.
            guard let baseDate = calendar.date(byAdding: .day, value: -week * 7, to: today) else { continue }
            // Roll back to Sunday so the date matches what the real scheduler
            // would have produced.
            let weekday = calendar.component(.weekday, from: baseDate)
            let daysBackToSunday = (weekday + 6) % 7  // 1=Sun → 0, 2=Mon → 1, …
            guard let sunday = calendar.date(byAdding: .day, value: -daysBackToSunday, to: baseDate) else { continue }

            // TDEE drift: 2400 → ~2280 over 12 weeks, with mild oscillation.
            let drift = Double(week) * -10.0
            let oscillation = sin(Double(week) * 0.9) * 25.0
            let tdee = 2400 + drift + oscillation

            let checkin = WeeklyCheckin(
                date: sunday,
                status: .applied,
                oldTarget: 2200,
                suggestedTarget: 2200,
                appliedTarget: 2200,
                reasonCode: .trendOnTrack,
                trendWeight: 83.0 + Double(week) * 0.25,
                trendChange14d: -0.5,
                avgCaloriesLogged14d: 2150,
                tdeeEstimate: tdee,
                weighingsCount7d: 5,
                logDaysCount7d: 6,
                trendStddev7d: 0.4
            )
            context.insert(checkin)
        }
    }
}
#endif
