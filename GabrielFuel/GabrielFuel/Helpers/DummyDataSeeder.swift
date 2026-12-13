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
        seedWaterEntries(context: context, today: today, calendar: calendar)
        seedRecipes(context: context, foods: foods, today: today, calendar: calendar)
        seedWeights(context: context, today: today, calendar: calendar)
        seedWeeklyCheckins(context: context, settings: settings, today: today, calendar: calendar)

        // Debug-only visual states for the weekly check-in card. Launch with
        // `-uiTestWeeklyCheckin` (eating on target) or `-uiTestCheckinAdherence`
        // (target ~450 kcal above what was actually eaten).
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTestWeeklyCheckin") || arguments.contains("-uiTestCheckinAdherence") {
            applyWeeklyCheckinScenario(
                context: context,
                settings: settings,
                today: today,
                calendar: calendar,
                adherenceGap: arguments.contains("-uiTestCheckinAdherence")
            )
        }

        try? context.save()
        print("[DummyDataSeeder] Seeded 90 days of demo data")
    }

    // MARK: - Weekly check-in scenario

    /// Makes this week's check-in card appear with a real suggestion: removes the
    /// seeded check-in for the current Sunday, replaces the every-3-days weigh-ins
    /// with daily ones (the gate needs 4 per week) and sets the target relative to
    /// what the seeded logs actually contain.
    private static func applyWeeklyCheckinScenario(
        context: ModelContext,
        settings: UserSettings,
        today: Date,
        calendar: Calendar,
        adherenceGap: Bool
    ) {
        let sunday = DateHelper.mostRecentSundayStart(today, calendar: calendar)
        for checkin in (try? context.fetch(FetchDescriptor<WeeklyCheckin>())) ?? [] where checkin.date == sunday {
            context.delete(checkin)
        }

        for entry in (try? context.fetch(FetchDescriptor<WeightEntry>())) ?? [] {
            context.delete(entry)
        }
        // −0.6 kg/week with light day-to-day noise, 35 days so a 14-day trend exists.
        for daysAgo in 0..<35 {
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let noise = sin(Double(daysAgo) * 1.3) * 0.15
            context.insert(WeightEntry(weight: 83.0 + Double(daysAgo) * 0.6 / 7 + noise, date: date))
        }

        let cutoff = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let logs = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.date >= cutoff }))) ?? []
        var perDay: [Date: Double] = [:]
        for entry in logs { perDay[calendar.startOfDay(for: entry.date), default: 0] += entry.calories }
        let average = perDay.isEmpty ? 2_000 : perDay.values.reduce(0, +) / Double(perDay.count)
        settings.dailyCalorieGoal = AdaptiveAlgorithmService.flooredCalorieTarget(average + (adherenceGap ? 450 : 0))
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
        let kcalPer100: Double
        let p: Double         // per 100
        let c: Double         // per 100
        let f: Double         // per 100
        let sugar: Double?
        let fiber: Double?
        let salt: Double?
        let baseUnit: String
        /// Optional named serving: its name + exact grams/ml.
        let serving: (name: String, grams: Double)?
        let favorite: Bool

        init(
            name: String, kcalPer100: Double, p: Double, c: Double, f: Double,
            sugar: Double? = nil, fiber: Double? = nil, salt: Double? = nil,
            baseUnit: String, serving: (name: String, grams: Double)?, favorite: Bool
        ) {
            self.name = name
            self.kcalPer100 = kcalPer100
            self.p = p
            self.c = c
            self.f = f
            self.sugar = sugar
            self.fiber = fiber
            self.salt = salt
            self.baseUnit = baseUnit
            self.serving = serving
            self.favorite = favorite
        }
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
        // Canonical per-100 (g/ml) figures pulled from common nutrition tables, plus a
        // sensible named serving with its exact gram/ml equivalent. They don't have to be
        // pharmacy-accurate — the goal is to look believable in the UI and demonstrate the
        // multi-unit display. Rows previously stored per-serving were converted to per-100
        // via per100 = kcal / servingSize × 100 (e.g. Haferflocken 152 @ 40g → 380).
        let seeds: [SeedFood] = [
            // Breakfast
            SeedFood(name: "Haferflocken", kcalPer100: 380, p: 13.5, c: 67.5, f: 6.5, sugar: 1.2, fiber: 10.0, salt: 0.02, baseUnit: "g", serving: ("Portion", 40), favorite: true),
            SeedFood(name: "Banane",       kcalPer100: 89,  p: 1.1,  c: 23.0, f: 0.3, sugar: 12.2, fiber: 2.6, salt: 0.0, baseUnit: "g", serving: ("Stück", 120), favorite: false),
            SeedFood(name: "Vollmilch",    kcalPer100: 65,  p: 3.4,  c: 4.8,  f: 3.6, sugar: 4.8, fiber: 0.0, salt: 0.12, baseUnit: "ml", serving: ("Glas", 200), favorite: false),
            SeedFood(name: "Vollkornbrot", kcalPer100: 247, p: 13.0, c: 41.0, f: 3.4, sugar: 3.5, fiber: 7.4, salt: 1.1, baseUnit: "g", serving: ("Scheibe", 45), favorite: false),
            SeedFood(name: "Joghurt",      kcalPer100: 79,  p: 5.4,  c: 5.7,  f: 4.2, sugar: 4.7, fiber: 0.0, salt: 0.15, baseUnit: "g", serving: ("Becher", 150), favorite: false),
            SeedFood(name: "Ei gekocht",   kcalPer100: 156, p: 12.6, c: 1.2,  f: 10.6, sugar: 0.6, fiber: 0.0, salt: 0.35, baseUnit: "g", serving: ("Stück", 50), favorite: true),
            SeedFood(name: "Erdnussbutter", kcalPer100: 627, p: 25.7, c: 22.3, f: 53.3, sugar: 6.8, fiber: 7.2, salt: 0.5, baseUnit: "g", serving: ("EL", 30), favorite: false),
            // Lunch
            SeedFood(name: "Hähnchenbrust", kcalPer100: 165, p: 31.0, c: 0.0, f: 3.6, sugar: 0.0, fiber: 0.0, salt: 0.18, baseUnit: "g", serving: ("Portion", 150), favorite: true),
            SeedFood(name: "Reis gekocht", kcalPer100: 130, p: 2.7,  c: 28.0, f: 0.3, sugar: 0.1, fiber: 0.4, salt: 0.01, baseUnit: "g", serving: ("Portion", 150), favorite: false),
            SeedFood(name: "Brokkoli",     kcalPer100: 34,  p: 2.8,  c: 7.0,  f: 0.4, sugar: 1.7, fiber: 2.6, salt: 0.08, baseUnit: "g", serving: ("Portion", 150), favorite: false),
            SeedFood(name: "Olivenöl",     kcalPer100: 884, p: 0.0,  c: 0.0,  f: 100.0, sugar: 0.0, fiber: 0.0, salt: 0.0, baseUnit: "ml", serving: ("EL", 10), favorite: false),
            SeedFood(name: "Avocado",      kcalPer100: 160, p: 2.0,  c: 9.0,  f: 15.0, sugar: 0.7, fiber: 6.7, salt: 0.02, baseUnit: "g", serving: ("Stück", 150), favorite: false),
            // Dinner
            SeedFood(name: "Lachs",        kcalPer100: 208, p: 20.0, c: 0.0, f: 13.0, sugar: 0.0, fiber: 0.0, salt: 0.15, baseUnit: "g", serving: ("Filet", 125), favorite: false),
            SeedFood(name: "Kartoffeln",   kcalPer100: 77,  p: 2.0,  c: 17.0, f: 0.1, sugar: 0.8, fiber: 2.2, salt: 0.02, baseUnit: "g", serving: ("Portion", 200), favorite: false),
            SeedFood(name: "Pasta gekocht", kcalPer100: 158, p: 5.8, c: 31.0, f: 0.9, sugar: 0.6, fiber: 1.8, salt: 0.01, baseUnit: "g", serving: ("Portion", 200), favorite: false),
            SeedFood(name: "Tomatensoße",  kcalPer100: 32,  p: 1.6,  c: 7.0,  f: 0.2, sugar: 4.5, fiber: 1.4, salt: 0.9, baseUnit: "g", serving: ("Portion", 125), favorite: false),
            // Snacks
            SeedFood(name: "Apfel",        kcalPer100: 52,  p: 0.3,  c: 14.0, f: 0.2, sugar: 10.4, fiber: 2.4, salt: 0.0, baseUnit: "g", serving: ("Stück", 150), favorite: true),
            SeedFood(name: "Mandeln",      kcalPer100: 579, p: 21.0, c: 22.0, f: 50.0, sugar: 4.4, fiber: 12.5, salt: 0.01, baseUnit: "g", serving: ("Handvoll", 30), favorite: false),
            SeedFood(name: "Schoko-Riegel", kcalPer100: 535, p: 7.0, c: 60.0, f: 30.0, sugar: 48.0, fiber: 3.0, salt: 0.25, baseUnit: "g", serving: ("Stück", 30), favorite: false),
            SeedFood(name: "Kaffee schwarz", kcalPer100: 2,  p: 0.1, c: 0.0,  f: 0.0, sugar: 0.0, fiber: 0.0, salt: 0.0, baseUnit: "ml", serving: ("Tasse", 200), favorite: true),
        ]

        var items: [FoodItem] = []
        for s in seeds {
            var opts: [ServingOption] = []
            if let serving = s.serving {
                opts.append(ServingOption(name: serving.name, gramEquivalent: serving.grams))
            }
            let f = FoodItem(
                name: s.name,
                caloriesPer100: s.kcalPer100,
                baseUnit: s.baseUnit,
                proteinPer100: s.p,
                carbsPer100: s.c,
                fatPer100: s.f,
                sugarPer100: s.sugar,
                fiberPer100: s.fiber,
                saltPer100: s.salt,
                servingOptions: opts,
                defaultServingIndex: opts.isEmpty ? 0 : 1,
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
            // Leave dinner open on today so Home shows realistic mid-day progress,
            // and skip dinner every ~11th historical day for variety.
            if daysAgo > 0 && daysAgo % 11 != 6 {
                seedDinner(context: context, foods: foods, day: day, daysAgo: daysAgo)
            }
            // Snack on today + ~60% of historical days
            if daysAgo == 0 || daysAgo % 5 != 0 {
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
        // `servings` is the quantity of the item's default serving unit (e.g. 2 Stück).
        let grams = item.servingSize * servings
        let t = item.totals(grams: grams)
        let m = item.micros(grams: grams)
        let entry = LogEntry(
            foodItem: item,
            foodName: item.name,
            servings: servings,
            servingLabel: item.servingUnit,
            calories: t.kcal,
            protein: t.protein,
            carbs: t.carbs,
            fat: t.fat,
            sugar: m.sugar,
            fiber: m.fiber,
            salt: m.salt,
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

    // MARK: - Water

    private static func seedWaterEntries(context: ModelContext, today: Date, calendar: Calendar) {
        let todayDrinks = [(9, 500), (12, 500), (15, 500)]
        for (hour, ml) in todayDrinks {
            let entry = WaterEntry(amountMl: ml, date: today)
            if let ts = calendar.date(bySettingHour: hour, minute: 15, second: 0, of: today) {
                entry.createdAt = ts
            }
            context.insert(entry)
        }
        for daysAgo in 1..<7 {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            for (idx, ml) in [500, 500, 500, 330].enumerated() {
                let entry = WaterEntry(amountMl: ml, date: day)
                if let ts = calendar.date(bySettingHour: 9 + idx * 3, minute: 0, second: 0, of: day) {
                    entry.createdAt = ts
                }
                context.insert(entry)
            }
        }
    }

    // MARK: - Recipes

    private static func seedRecipes(context: ModelContext, foods: [FoodItem], today: Date, calendar: Calendar) {
        guard foods.count >= 18 else { return }
        let specs: [(name: String, notes: String, yield: Double, favorite: Bool, usedDaysAgo: Int, parts: [(Int, Double)])] = [
            (
                "Hähnchen-Reis-Bowl",
                "Mein Standard-Mittagessen nach dem Training",
                1, true, 1,
                [(7, 1.5), (8, 1.2), (9, 1.0), (10, 1.0)]
            ),
            (
                "Lachs mit Kartoffeln",
                "Schnelles Abendessen aus dem Ofen",
                2, true, 2,
                [(12, 2.0), (13, 2.0), (9, 1.5), (10, 1.0)]
            ),
            (
                "Joghurt-Mandel-Snack",
                "Nachmittags gegen Heißhunger",
                1, false, 3,
                [(4, 1.0), (16, 1.0), (17, 0.8)]
            )
        ]

        for spec in specs {
            let recipe = Recipe(
                name: spec.name,
                notes: spec.notes,
                servingsYield: spec.yield,
                isFavorite: spec.favorite
            )
            recipe.lastUsedAt = calendar.date(byAdding: .day, value: -spec.usedDaysAgo, to: today)
            context.insert(recipe)
            var list: [RecipeIngredient] = []
            for (foodIdx, servings) in spec.parts {
                let item = foods[foodIdx]
                let grams = item.servingSize * servings
                let t = item.totals(grams: grams)
                let m = item.micros(grams: grams)
                let ing = RecipeIngredient(
                    foodItem: item,
                    foodName: item.name,
                    servings: servings,
                    calories: t.kcal,
                    protein: t.protein,
                    carbs: t.carbs,
                    fat: t.fat,
                    sugar: m.sugar,
                    fiber: m.fiber,
                    salt: m.salt
                )
                ing.recipe = recipe
                context.insert(ing)
                list.append(ing)
            }
            recipe.ingredients = list
            recipe.recomputeTotals()
        }
    }

    // MARK: - Weight

    private static func seedWeights(context: ModelContext, today: Date, calendar: Calendar) {
        // 90 → 0 days ago, mapping to ~88.5kg → 83.0kg (≈ -0.43 kg/wk) plus mild
        // sinusoidal noise so the chart looks alive instead of perfectly linear.
        for daysAgo in stride(from: 0, through: 87, by: 3) {
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let progress = Double(daysAgo) / 90.0          // 0..1 (today..oldest)
            let trend = 83.0 + progress * 5.5              // 83 today → 88.5 90 days ago
            let noise = sin(Double(daysAgo) * 0.65) * 0.22
            let weight = ((trend + noise) * 10).rounded() / 10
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
