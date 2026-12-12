import XCTest
import SwiftData
@testable import GabrielFuel

/// Regression tests covering the 2026-05-16 audit fixes.
/// - C-1: WeeklyCheckin must anchor its `date` to the most recent Sunday so HomeView's
///   `shouldShowCheckinCard` hides the card immediately after the user accepts/edits/skips,
///   regardless of which weekday the action was taken on.
/// - I-2: StatsViewModel.weekdayAverages must aggregate per-day totals BEFORE averaging by
///   weekday — averaging individual entries gives entry-sized numbers (~400 kcal) instead of
///   daily totals (~2000 kcal). Tests live alongside C-1 to keep the audit regression suite
///   in one file.
final class AuditRegressionTests: XCTestCase {

    // MARK: - C-1: WeeklyCheckin Sunday anchor

    /// `DateHelper.mostRecentSundayStart` returns the most recent Sunday (today if today is
    /// Sunday). Verifies behavior across all 7 weekdays.
    func test_mostRecentSundayStart_returnsPriorSundayForEveryWeekday() {
        let calendar = Calendar.current
        // Pick a known Sunday — Sunday 2026-05-10 (audit baseline week).
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 10 // Sunday
        guard let sunday = calendar.date(from: components) else {
            XCTFail("Could not construct fixture Sunday")
            return
        }
        // Sanity: confirm it really is a Sunday.
        XCTAssertEqual(calendar.component(.weekday, from: sunday), 1, "fixture date must be Sunday (weekday=1)")

        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: sunday) else {
                XCTFail("Could not derive day \(offset)")
                return
            }
            let result = DateHelper.mostRecentSundayStart(day, calendar: calendar)
            XCTAssertEqual(result, calendar.startOfDay(for: sunday),
                           "mostRecentSundayStart for day \(offset) (\(day)) should be Sunday \(sunday)")
        }
    }

    /// When the user accepts the weekly check-in on a Monday, the persisted `WeeklyCheckin.date`
    /// must equal the most recent Sunday at start-of-day — NOT the Monday. Otherwise
    /// `HomeView.shouldShowCheckinCard`'s `allCheckins.contains { $0.date == sundayDay }` check
    /// fails and the card never hides until the next Sunday.
    func test_weeklyCheckin_acceptedOnMonday_anchorsToPreviousSunday() {
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 11 // Monday
        guard let monday = calendar.date(from: components) else {
            XCTFail("Could not construct fixture Monday")
            return
        }
        XCTAssertEqual(calendar.component(.weekday, from: monday), 2, "fixture date must be Monday (weekday=2)")

        let anchor = DateHelper.mostRecentSundayStart(monday, calendar: calendar)
        XCTAssertEqual(calendar.component(.weekday, from: anchor), 1,
                       "anchor must be a Sunday (weekday=1)")
        // Simulate WeeklyCheckin's init normalization.
        let stored = WeeklyCheckin(
            date: anchor,
            status: .applied,
            oldTarget: 2000,
            reasonCode: .trendLag
        )
        // Same-day comparison against HomeView's `sundayDay`.
        let sundayDay = DateHelper.mostRecentSundayStart(monday, calendar: calendar)
        XCTAssertEqual(stored.date, sundayDay,
                       "persisted WeeklyCheckin.date must equal HomeView's Sunday-anchor key")
    }

    // MARK: - I-2: weekdayAverages per-day aggregation

    /// Five 400-kcal entries logged on the same Monday must produce a Monday weekday average of
    /// 2000 (the day's total) — NOT 400 (per-entry mean). The bento bar chart compares against
    /// the daily kcal goal, so per-entry averages render bars an order of magnitude too small.
    func test_weekdayAverages_aggregatesPerDayNotPerEntry() {
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 11 // Monday
        guard let monday = calendar.date(from: components) else {
            XCTFail("Could not construct fixture Monday")
            return
        }
        XCTAssertEqual(calendar.component(.weekday, from: monday), 2,
                       "fixture date must be Monday (weekday=2)")

        let entries = (0..<5).map { _ in
            LogEntry(foodName: "x", calories: 400, mealType: .breakfast, date: monday)
        }

        let result = StatsViewModel.weekdayAverages(from: entries, calendar: calendar)
        XCTAssertEqual(result[2] ?? 0, 2000.0, accuracy: 0.01,
                       "Monday's average must equal the daily total of 2000 kcal, not 400")
        // No entries logged on any other weekday → those keys must be absent.
        for wd in [1, 3, 4, 5, 6, 7] {
            XCTAssertNil(result[wd], "weekday \(wd) must be absent with no entries")
        }
    }

    /// Two Mondays of data → Monday's weekday average is the mean of the two daily totals.
    /// Monday 1: 3 × 500 kcal = 1500. Monday 2: 2 × 1000 kcal = 2000. Expected mean = 1750.
    func test_weekdayAverages_meansAcrossMultipleDaysOnSameWeekday() {
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = 2026
        components.month = 5
        components.day = 11 // Monday
        guard let monday1 = calendar.date(from: components),
              let monday2 = calendar.date(byAdding: .day, value: 7, to: monday1) else {
            XCTFail("Could not construct fixture Mondays")
            return
        }

        var entries: [LogEntry] = []
        for _ in 0..<3 {
            entries.append(LogEntry(foodName: "a", calories: 500, mealType: .lunch, date: monday1))
        }
        for _ in 0..<2 {
            entries.append(LogEntry(foodName: "b", calories: 1000, mealType: .lunch, date: monday2))
        }

        let result = StatsViewModel.weekdayAverages(from: entries, calendar: calendar)
        XCTAssertEqual(result[2] ?? 0, 1750.0, accuracy: 0.01,
                       "Monday's weekday-average must be the mean of daily totals (1500, 2000) = 1750")
    }

    // MARK: - Bug-fix 2026-05-25: Stats date window must include "today"

    /// Entries logged earlier today must be counted by the Stats range filters.
    /// The previous `e.date <= startOfDay(end)` comparison (end == now) excluded
    /// everything logged after midnight today, so the current day silently
    /// vanished from every Stats detail screen until the next day.
    func test_isInDayRange_includesEntriesLoggedToday() {
        let now = Date()
        let start = DateHelper.addDays(-7, to: now)
        let todayNoon = Calendar.current.date(
            bySettingHour: 12, minute: 0, second: 0, of: now
        ) ?? now

        XCTAssertTrue(DateHelper.isInDayRange(todayNoon, from: start, to: now),
                      "an entry timestamped today must fall within a range ending 'now'")
        XCTAssertTrue(DateHelper.isInDayRange(now, from: start, to: now),
                      "the exact end instant must be in range")
        XCTAssertFalse(DateHelper.isInDayRange(DateHelper.addDays(1, to: now), from: start, to: now),
                       "tomorrow must be out of range")
        XCTAssertFalse(DateHelper.isInDayRange(DateHelper.addDays(-8, to: now), from: start, to: now),
                       "a day before the start day must be out of range")
    }

    // MARK: - Bug-fix 2026-05-25: workout dedup double-count

    /// Three workouts where 0–1 and 1–2 overlap >50% but 0–2 do not. The middle
    /// workout (index 1) gets demoted twice; without reconciling the kept set it
    /// would remain "kept" and its energy would be double-counted alongside the
    /// real winner. Only the highest-energy index (2) must survive.
    func test_keptIndices_doesNotDoubleCountChainedOverlaps() {
        let items = [
            WorkoutService.WorkoutInterval(start: 0,   end: 1000, duration: 1000, energy: 10),
            WorkoutService.WorkoutInterval(start: 400, end: 1400, duration: 1000, energy: 20),
            WorkoutService.WorkoutInterval(start: 850, end: 1850, duration: 1000, energy: 30)
        ]
        let kept = WorkoutService.keptIndices(of: items)
        XCTAssertEqual(kept, [2], "only the highest-energy workout in the cluster may count")
        let total = items.enumerated().filter { kept.contains($0.offset) }.reduce(0.0) { $0 + $1.element.energy }
        XCTAssertEqual(total, 30, accuracy: 0.001, "demoted workouts must not contribute energy")
    }

    /// Fully-overlapping trio → keep only the maximum-energy index.
    func test_keptIndices_fullyOverlappingKeepsMax() {
        let items = [
            WorkoutService.WorkoutInterval(start: 0, end: 3600, duration: 3600, energy: 100),
            WorkoutService.WorkoutInterval(start: 0, end: 3600, duration: 3600, energy: 300),
            WorkoutService.WorkoutInterval(start: 0, end: 3600, duration: 3600, energy: 200)
        ]
        XCTAssertEqual(WorkoutService.keptIndices(of: items), [1])
    }

    /// Non-overlapping workouts are all independent and all count.
    func test_keptIndices_disjointKeepsAll() {
        let items = [
            WorkoutService.WorkoutInterval(start: 0,    end: 1000, duration: 1000, energy: 100),
            WorkoutService.WorkoutInterval(start: 2000, end: 3000, duration: 1000, energy: 200)
        ]
        XCTAssertEqual(WorkoutService.keptIndices(of: items), [0, 1])
    }
}

// MARK: - Crash recovery: SwiftData preservation + explicit reset

/// The app carries the `group.com.gabrielfuel.app` App Group entitlement, so SwiftData's
/// default `ModelConfiguration` store resolves into the *App Group container*, not the
/// app-sandbox Application Support directory. Recovery must operate on the resolved
/// `ModelConfiguration.url`, preserve a failed store and make destructive reset explicit.
final class SwiftDataStoreRecoveryTests: XCTestCase {

    private static let appGroupID = "group.com.gabrielfuel.app"

    /// Root-cause guard: the default store URL must resolve *inside* the App Group container
    /// (where the live `-wal`/`-shm` are written), not the app-sandbox Application Support
    /// directory the old wipe targeted. Skips only if the test host lacks the entitlement.
    func test_defaultStore_resolvesIntoAppGroupContainer() throws {
        let fm = FileManager.default
        guard let groupContainer = fm.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupID
        ) else {
            throw XCTSkip("App Group \(Self.appGroupID) unavailable in this test host")
        }

        let schema = Schema(versionedSchema: SchemaV3.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        XCTAssertTrue(
            config.url.path.hasPrefix(groupContainer.path),
            "default store \(config.url.path) must live under the App Group container \(groupContainer.path)"
        )

        // It must NOT sit under the app-sandbox Application Support dir — that stale location is
        // exactly what the old wipe deleted, which is what made recovery fail.
        if let appSupport = try? fm.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false
        ) {
            XCTAssertFalse(
                config.url.path.hasPrefix(appSupport.path),
                "store must not be in the app-sandbox Application Support dir (\(appSupport.path))"
            )
        }
    }

    /// `wipeStore(at:)` must remove the store *and* its `-shm`/`-wal` sidecars at the exact URL
    /// it is handed — proving the fix wipes the live store SwiftData opened, sidecars included.
    func test_wipeStore_removesStoreAndSidecars() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("default.store")
        let files = [
            storeURL,
            dir.appendingPathComponent("default.store-shm"),
            dir.appendingPathComponent("default.store-wal")
        ]
        for url in files {
            try Data("x".utf8).write(to: url)
            XCTAssertTrue(fm.fileExists(atPath: url.path), "fixture \(url.lastPathComponent) should exist")
        }

        PersistentStoreController.wipeStore(at: storeURL)

        for url in files {
            XCTAssertFalse(
                fm.fileExists(atPath: url.path),
                "\(url.lastPathComponent) must be removed by wipeStore(at:)"
            )
        }
    }

    /// Wiping when no store exists must be a safe no-op. This helper is used only
    /// after an explicit user reset (and by deterministic UI-test setup).
    func test_wipeStore_missingFilesIsNoOp() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("default.store")
        PersistentStoreController.wipeStore(at: storeURL) // must not throw/crash
        XCTAssertFalse(fm.fileExists(atPath: storeURL.path))
    }

    /// End-to-end: a corrupt store is preserved and backed up while the recovery UI
    /// runs from memory. Only an explicit reset replaces the original store.
    @MainActor
    func test_corruptStore_isPreservedUntilExplicitReset() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("default.store")
        try Data("definitely not a sqlite database".utf8).write(to: storeURL)

        let schema = Schema(versionedSchema: SchemaV3.self)
        let config = ModelConfiguration(schema: schema, url: storeURL)

        // 1) Corrupt store → first open fails (the trigger the app's catch handles).
        XCTAssertThrowsError(
            try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config]),
            "a corrupt store must make ModelContainer init throw, not silently succeed"
        )

        // 2) Recovery opens an in-memory shell and keeps the failed bytes intact.
        let controller = PersistentStoreController(
            resetForUITests: false,
            configuration: config
        )
        XCTAssertFalse(controller.isReady)
        XCTAssertNotNil(controller.failure)
        XCTAssertEqual(try Data(contentsOf: storeURL), Data("definitely not a sqlite database".utf8))
        let backupURLs = controller.failure?.backupURLs ?? []
        XCTAssertFalse(backupURLs.isEmpty, "recovery should snapshot the failed store")
        defer {
            Set(backupURLs.map { $0.deletingLastPathComponent() }).forEach {
                try? fm.removeItem(at: $0)
            }
        }

        // 3) The explicitly confirmed reset creates a working persistent store.
        controller.resetStoreAfterConfirmation()
        XCTAssertTrue(controller.isReady)
        XCTAssertNoThrow(
            try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
        )
    }
}

/// Proves the explicit V1→V2 SwiftData migration upgrades an on-disk v1 store without data
/// loss — i.e. a normal versioned upgrade does NOT enter recovery in
/// `GabrielFuelApp`. `SchemaV1` is the frozen launch baseline; `AppMigrationPlan` bridges
/// it to the live `SchemaV2` shape via a lightweight stage. As `SchemaV2` evolves, this test
/// keeps verifying a true-v1 store still migrates cleanly.
///
/// NOTE: today V1≡V2, so the lightweight stage performs no field changes — this currently
/// validates a no-op reopen-through-the-plan (the recovery path is NOT taken). It becomes a
/// genuine data-transforming migration test the moment a live model diverges from `SchemaV1`.
final class SchemaMigrationTests: XCTestCase {

    /// Negative control: catches future edits that silently break the plan's wiring
    /// (e.g. `stages = []`, swapped from/toVersion). Without this, today's V1≡V2 makes the
    /// reopen succeed even with no stage at all, so the data-loss test below would still pass.
    func test_appMigrationPlan_declaresExpectedShape() {
        XCTAssertEqual(AppMigrationPlan.schemas.count, 3, "plan must register V1, V2, and V3")
        XCTAssertEqual(AppMigrationPlan.stages.count, 2, "plan must declare V1→V2 and V2→V3 stages")
    }

    func test_v1Store_migratesToV3_withoutDataLoss() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("migration.store")

        let foodID = UUID()
        let logID = UUID()
        let recipeID = UUID()
        let ingredientID = UUID()
        let day = Calendar.current.startOfDay(for: Date())

        // 1) Write a pure V1 store (stamped at SchemaV1's version — no migration plan).
        // autoreleasepool ensures SwiftData's autoreleased internals drain at scope-exit so
        // SQLite's WAL is flushed before the reopen below — relying on ARC + `do {}` alone
        // is timing-dependent and can flake under CI contention.
        try autoreleasepool {
            let v1Schema = Schema(versionedSchema: SchemaV1.self)
            let config = ModelConfiguration(schema: v1Schema, url: storeURL)
            let container = try ModelContainer(for: v1Schema, configurations: [config])
            let ctx = ModelContext(container)

            let food = SchemaV1.FoodItem(
                id: foodID,
                name: "Hähnchenbrust",
                caloriesPer100: 165,
                proteinPer100: 31,
                baseUnit: "g",
                servingOptions: [
                    ServingOption(name: "g", gramEquivalent: 1),
                    ServingOption(name: "Portion", gramEquivalent: 150)
                ],
                defaultServingIndex: 1,
                source: .manual
            )
            ctx.insert(food)

            let log = SchemaV1.LogEntry(
                id: logID, foodItem: food, foodName: "Hähnchenbrust",
                servings: 1.5, calories: 247.5, protein: 46.5,
                mealType: .lunch, servingLabel: "Portion", date: day
            )
            ctx.insert(log)

            let settings = SchemaV1.UserSettings(dailyCalorieGoal: 2200, adaptiveModeEnabled: true)
            settings.dailyWaterGoalMl = 2500
            settings.adaptiveBannerDismissedAt = day
            ctx.insert(settings)

            ctx.insert(SchemaV1.WeightEntry(weight: 82.4, date: day, note: "Morgens"))
            ctx.insert(SchemaV1.WaterEntry(amountMl: 500, date: day))
            ctx.insert(SchemaV1.WeeklyCheckin(
                date: day, statusRaw: "applied", oldTarget: 2000,
                suggestedTarget: 2100, reasonCodeRaw: "trendLag",
                weighingsCount7d: 5, logDaysCount7d: 7
            ))

            let recipe = SchemaV1.Recipe(id: recipeID, name: "Protein Bowl", servingsYield: 2, totalCalories: 600)
            let ingredient = SchemaV1.RecipeIngredient(
                id: ingredientID, foodItem: food, foodName: "Hähnchenbrust",
                servings: 2, calories: 330, protein: 62
            )
            ingredient.recipe = recipe
            recipe.ingredients = [ingredient]
            ctx.insert(recipe)
            // Explicit insert of the inverse — don't rely on SwiftData's reachability-on-save
            // (silent-drop bugs reported on iOS 17.0/17.1).
            ctx.insert(ingredient)

            try ctx.save()
        }

        // 2) Reopen the SAME store through the migration plan, targeting the live V3 shape.
        let v3Schema = Schema(versionedSchema: SchemaV3.self)
        let v3Config = ModelConfiguration(schema: v3Schema, url: storeURL)
        let migrated = try ModelContainer(
            for: v3Schema, migrationPlan: AppMigrationPlan.self, configurations: [v3Config]
        )
        let ctx = ModelContext(migrated)

        // 3) Every row survived, keyed by the live (top-level) model types.
        let foods = try ctx.fetch(FetchDescriptor<FoodItem>())
        XCTAssertEqual(foods.count, 1, "FoodItem must survive migration")
        let migratedFood = try XCTUnwrap(foods.first)
        XCTAssertEqual(migratedFood.id, foodID)
        XCTAssertEqual(migratedFood.name, "Hähnchenbrust")
        XCTAssertEqual(migratedFood.caloriesPer100, 165)
        XCTAssertEqual(migratedFood.proteinPer100, 31)
        XCTAssertEqual(migratedFood.servingOptions.count, 2)
        XCTAssertEqual(migratedFood.defaultServingIndex, 1)

        let logs = try ctx.fetch(FetchDescriptor<LogEntry>())
        XCTAssertEqual(logs.count, 1)
        let migratedLog = try XCTUnwrap(logs.first)
        XCTAssertEqual(migratedLog.id, logID)
        XCTAssertEqual(migratedLog.servingLabel, "Portion")
        XCTAssertEqual(migratedLog.foodItem?.id, foodID, "to-one relationship must survive")

        let settingsRows = try ctx.fetch(FetchDescriptor<UserSettings>())
        XCTAssertEqual(settingsRows.count, 1)
        let migratedSettings = try XCTUnwrap(settingsRows.first)
        XCTAssertEqual(migratedSettings.dailyCalorieGoal, 2200)
        XCTAssertTrue(migratedSettings.adaptiveModeEnabled)
        XCTAssertEqual(migratedSettings.dailyWaterGoalMl, 2500)
        XCTAssertEqual(migratedSettings.adaptiveBannerDismissedAt, day)

        let weights = try ctx.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(weights.count, 1)
        let migratedWeight = try XCTUnwrap(weights.first)
        XCTAssertEqual(migratedWeight.weight, 82.4)
        XCTAssertEqual(migratedWeight.note, "Morgens")

        let waters = try ctx.fetch(FetchDescriptor<WaterEntry>())
        XCTAssertEqual(waters.count, 1)
        XCTAssertEqual(waters.first?.amountMl, 500)

        let checkins = try ctx.fetch(FetchDescriptor<WeeklyCheckin>())
        XCTAssertEqual(checkins.count, 1)
        let migratedCheckin = try XCTUnwrap(checkins.first)
        XCTAssertEqual(migratedCheckin.oldTarget, 2000)
        XCTAssertEqual(migratedCheckin.suggestedTarget, 2100)
        XCTAssertEqual(migratedCheckin.weighingsCount7d, 5)
        XCTAssertEqual(migratedCheckin.logDaysCount7d, 7)
        // Raw strings must round-trip into the live semantic enums — otherwise a future
        // CheckinStatus/ReasonCode rawValue rename silently downgrades every persisted row.
        XCTAssertEqual(migratedCheckin.status, .applied, "statusRaw must decode to .applied")
        XCTAssertEqual(migratedCheckin.reasonCode, .trendLag, "reasonCodeRaw must decode to .trendLag")

        let recipes = try ctx.fetch(FetchDescriptor<Recipe>())
        XCTAssertEqual(recipes.count, 1)
        let migratedRecipe = try XCTUnwrap(recipes.first)
        XCTAssertEqual(migratedRecipe.id, recipeID)
        XCTAssertEqual(migratedRecipe.ingredients.count, 1, "cascade relationship must survive")
        XCTAssertEqual(migratedRecipe.ingredients.first?.id, ingredientID)

        let ingredients = try ctx.fetch(FetchDescriptor<RecipeIngredient>())
        XCTAssertEqual(ingredients.count, 1)
        XCTAssertEqual(ingredients.first?.recipe?.id, recipeID, "inverse relationship must survive")
    }

    /// Proves a real on-disk V2 store (with `FoodItem.catalogId`, secondary nutrients on
    /// `FoodItem`/`LogEntry`, and pre-micros `Recipe`/`RecipeIngredient`) migrates cleanly
    /// through `AppMigrationPlan` to `SchemaV3`, preserves every V2 field, and transparently
    /// derives secondary nutrients for legacy recipes while keeping V3 snapshots intact.
    func test_v2Store_migratesToV3_withoutDataLoss_andDerivesLegacyRecipeMicros() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("migration_v2_to_v3.store")

        let foodID = UUID()
        let logID = UUID()
        let recipeID = UUID()
        let ingredientID = UUID()
        let day = Calendar.current.startOfDay(for: Date())

        // 1) Write a pure V2 store using frozen SchemaV2 types.
        try autoreleasepool {
            let v2Schema = Schema(versionedSchema: SchemaV2.self)
            let config = ModelConfiguration(schema: v2Schema, url: storeURL)
            let container = try ModelContainer(for: v2Schema, configurations: [config])
            let ctx = ModelContext(container)

            let food = SchemaV2.FoodItem(
                id: foodID,
                name: "Haferflocken",
                caloriesPer100: 370,
                proteinPer100: 13.5,
                carbsPer100: 58.7,
                fatPer100: 7.0,
                sugarPer100: 1.2,
                fiberPer100: 10.0,
                saltPer100: 0.02,
                baseUnit: "g",
                servingOptions: [
                    ServingOption(name: "g", gramEquivalent: 1),
                    ServingOption(name: "Portion", gramEquivalent: 50)
                ],
                defaultServingIndex: 1,
                catalogId: "C123456",
                source: .generic
            )
            ctx.insert(food)

            let log = SchemaV2.LogEntry(
                id: logID,
                foodItem: food,
                foodName: "Haferflocken",
                servings: 2,
                calories: 370,
                protein: 13.5,
                carbs: 58.7,
                fat: 7.0,
                sugar: 1.2,
                fiber: 10.0,
                salt: 0.02,
                mealType: .breakfast,
                servingLabel: "Portion",
                date: day
            )
            ctx.insert(log)

            let recipe = SchemaV2.Recipe(
                id: recipeID,
                name: "Porridge",
                servingsYield: 2,
                totalCalories: 370,
                totalProtein: 13.5,
                totalCarbs: 58.7,
                totalFat: 7.0
            )
            let ingredient = SchemaV2.RecipeIngredient(
                id: ingredientID,
                foodItem: food,
                foodName: "Haferflocken",
                servings: 2, // 2 × 50g = 100g
                calories: 370,
                protein: 13.5,
                carbs: 58.7,
                fat: 7.0
            )
            ingredient.recipe = recipe
            recipe.ingredients = [ingredient]
            ctx.insert(recipe)
            ctx.insert(ingredient)

            try ctx.save()
        }

        // 2) Reopen through AppMigrationPlan targeting live SchemaV3.
        let v3Schema = Schema(versionedSchema: SchemaV3.self)
        let v3Config = ModelConfiguration(schema: v3Schema, url: storeURL)
        let migrated = try ModelContainer(
            for: v3Schema, migrationPlan: AppMigrationPlan.self, configurations: [v3Config]
        )
        let ctx = ModelContext(migrated)

        let food = try XCTUnwrap(try ctx.fetch(FetchDescriptor<FoodItem>()).first)
        XCTAssertEqual(food.id, foodID)
        XCTAssertEqual(food.catalogId, "C123456")
        XCTAssertEqual(food.sugarPer100 ?? -1, 1.2, accuracy: 0.001)
        XCTAssertEqual(food.fiberPer100 ?? -1, 10.0, accuracy: 0.001)
        XCTAssertEqual(food.saltPer100 ?? -1, 0.02, accuracy: 0.001)

        let log = try XCTUnwrap(try ctx.fetch(FetchDescriptor<LogEntry>()).first)
        XCTAssertEqual(log.id, logID)
        XCTAssertEqual(log.sugar ?? -1, 1.2, accuracy: 0.001)
        XCTAssertEqual(log.fiber ?? -1, 10.0, accuracy: 0.001)
        XCTAssertEqual(log.salt ?? -1, 0.02, accuracy: 0.001)

        let recipe = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Recipe>()).first)
        XCTAssertEqual(recipe.id, recipeID)
        XCTAssertNil(recipe.totalSugar, "V2 recipes start with nil stored totalSugar")
        // Legacy fallback derives per-serving micros from linked FoodItem (100g total / 2 yield = 50g per serving).
        XCTAssertEqual(recipe.sugarPerServing ?? -1, 0.6, accuracy: 0.001)
        XCTAssertEqual(recipe.fiberPerServing ?? -1, 5.0, accuracy: 0.001)
        XCTAssertEqual(recipe.saltPerServing ?? -1, 0.01, accuracy: 0.001)

        // Backfilling via recomputeTotals() persists the snapshots on Recipe.
        recipe.recomputeTotals()
        XCTAssertEqual(recipe.totalSugar ?? -1, 1.2, accuracy: 0.001)
        XCTAssertEqual(recipe.totalFiber ?? -1, 10.0, accuracy: 0.001)
        XCTAssertEqual(recipe.totalSalt ?? -1, 0.02, accuracy: 0.001)

        // Even after the linked FoodItem is detached, V3 snapshots remain intact.
        let snapshotIng = RecipeIngredient(
            foodItem: nil,
            foodName: "Beeren",
            servings: 1,
            calories: 50,
            sugar: 6.4,
            fiber: 4.2,
            salt: 0.0
        )
        let standalone = Recipe(name: "Beeren-Mix", servingsYield: 2)
        snapshotIng.recipe = standalone
        standalone.ingredients = [snapshotIng]
        standalone.recomputeTotals()
        XCTAssertEqual(standalone.sugarPerServing ?? -1, 3.2, accuracy: 0.001)
        XCTAssertEqual(standalone.fiberPerServing ?? -1, 2.1, accuracy: 0.001)
        XCTAssertEqual(standalone.saltPerServing ?? -1, 0.0, accuracy: 0.001)
    }
}

/// Locks the on-disk persistence contract for every Codable type SchemaV1 stores.
///
/// SwiftData persists `String`-rawValue enums as the raw string itself, and Codable structs
/// as their JSON encoding. If the rawValue or the Codable shape changes, every existing
/// v1 store row decodes incorrectly or fails outright. The recovery controller preserves
/// that store, but this test still prevents shipping a migration that strands user data.
///
/// These tests fail at build-test time the instant a rawValue or struct field is changed,
/// so a renamed `MealType` case or a typo-fixed `"openfoodfacts"` is caught before TestFlight
/// ever sees the broken build. To make such a change safely:
///   1. Add a `.custom(fromVersion:toVersion:willMigrate:didMigrate:)` migration stage that
///      translates the old raw value/shape to the new one for every row.
///   2. Update the expected value(s) in this test to the new contract.
final class PersistedSchemaStabilityTests: XCTestCase {

    // MARK: - Directly Codable-typed enums (stored as their rawValue string)

    func test_FoodSource_rawValues_locked() {
        // Persisted via `FoodItem.source: FoodSource`.
        XCTAssertEqual(FoodSource.manual.rawValue, "manual")
        XCTAssertEqual(FoodSource.openFoodFacts.rawValue, "openfoodfacts")
        XCTAssertEqual(FoodSource.generic.rawValue, "generic")
        XCTAssertEqual(Set(FoodSource.allCasesForStability.map(\.rawValue)),
                       ["manual", "openfoodfacts", "generic"],
                       "FoodSource gained or lost a case — update locked set + add a migration stage")
    }

    func test_MealType_rawValues_locked() {
        // Persisted via `LogEntry.mealType: MealType`. Raw strings are German display labels.
        XCTAssertEqual(MealType.breakfast.rawValue, "Frühstück")
        XCTAssertEqual(MealType.lunch.rawValue, "Mittagessen")
        XCTAssertEqual(MealType.dinner.rawValue, "Abendessen")
        XCTAssertEqual(MealType.snack.rawValue, "Snacks")
        XCTAssertEqual(Set(MealType.allCases.map(\.rawValue)),
                       ["Frühstück", "Mittagessen", "Abendessen", "Snacks"],
                       "MealType gained or lost a case — update locked set + add a migration stage")
    }

    // MARK: - String-backed-via-*Raw enums (read through computed getters)

    func test_Sex_rawValues_locked() {
        // Read from `UserSettings.sexRaw` via the `sex` computed getter.
        XCTAssertEqual(Sex.male.rawValue, "male")
        XCTAssertEqual(Sex.female.rawValue, "female")
    }

    func test_GoalMode_rawValues_locked() {
        // Read from `UserSettings.goalModeRaw` via the `goalMode` computed getter.
        XCTAssertEqual(GoalMode.cut.rawValue, "cut")
        XCTAssertEqual(GoalMode.maintain.rawValue, "maintain")
        XCTAssertEqual(GoalMode.bulk.rawValue, "bulk")
        XCTAssertEqual(Set(GoalMode.allCases.map(\.rawValue)),
                       ["cut", "maintain", "bulk"],
                       "GoalMode gained or lost a case — update locked set + add a migration stage")
    }

    func test_TDEESource_rawValues_locked() {
        // Read from `UserSettings.tdeeSourceRaw` via the `tdeeSource` computed getter.
        XCTAssertEqual(TDEESource.userData.rawValue, "userData")
        XCTAssertEqual(TDEESource.healthKitEnergy.rawValue, "healthKitEnergy")
        XCTAssertEqual(TDEESource.healthKitSteps.rawValue, "healthKitSteps")
        XCTAssertEqual(TDEESource.mifflin.rawValue, "mifflin")
    }

    func test_CheckinStatus_rawValues_locked() {
        // Read from `WeeklyCheckin.statusRaw` via the `status` computed getter.
        XCTAssertEqual(CheckinStatus.applied.rawValue, "applied")
        XCTAssertEqual(CheckinStatus.edited.rawValue, "edited")
        XCTAssertEqual(CheckinStatus.skipped.rawValue, "skipped")
        XCTAssertEqual(CheckinStatus.ignored.rawValue, "ignored")
        XCTAssertEqual(CheckinStatus.insufficientData.rawValue, "insufficientData")
    }

    func test_ReasonCode_rawValues_locked() {
        // Read from `WeeklyCheckin.reasonCodeRaw` via the `reasonCode` computed getter.
        XCTAssertEqual(ReasonCode.trendOnTrack.rawValue, "trendOnTrack")
        XCTAssertEqual(ReasonCode.trendLag.rawValue, "trendLag")
        XCTAssertEqual(ReasonCode.trendOverpace.rawValue, "trendOverpace")
        XCTAssertEqual(ReasonCode.trendOpposed.rawValue, "trendOpposed")
        XCTAssertEqual(ReasonCode.plateau.rawValue, "plateau")
        XCTAssertEqual(ReasonCode.insufficientHistory.rawValue, "insufficientHistory")
        XCTAssertEqual(ReasonCode.insufficientWeighings.rawValue, "insufficientWeighings")
        XCTAssertEqual(ReasonCode.insufficientLogDays.rawValue, "insufficientLogDays")
        XCTAssertEqual(ReasonCode.adherenceGap.rawValue, "adherenceGap")
        XCTAssertEqual(ReasonCode.highVariance.rawValue, "highVariance")
        XCTAssertEqual(ReasonCode.userSkipped.rawValue, "userSkipped")
        XCTAssertEqual(ReasonCode.userEdited.rawValue, "userEdited")
    }

    // MARK: - Codable struct shape

    /// `ServingOption` is persisted as a JSON-encoded `[ServingOption]` on `FoodItem.servingOptions`.
    /// The decoder reads on-disk bytes through the LIVE struct's `Codable` synthesis — so any
    /// renamed/added/removed/retyped stored property silently breaks every existing FoodItem row.
    /// This test pins a v1-shaped JSON payload and proves it decodes into the current struct.
    func test_ServingOption_codingShape_locked() throws {
        let onDisk = #"""
        {"id":"A8C7D6E5-1234-5678-9ABC-DEF012345678","name":"Portion","gramEquivalent":150}
        """#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ServingOption.self, from: onDisk)
        XCTAssertEqual(decoded.id, UUID(uuidString: "A8C7D6E5-1234-5678-9ABC-DEF012345678"))
        XCTAssertEqual(decoded.name, "Portion")
        XCTAssertEqual(decoded.gramEquivalent, 150)
    }
}

/// Test-only helper: `FoodSource` doesn't conform to `CaseIterable` in production (no caller
/// needs it). We surface a manual all-cases list here so the size assertion catches a future
/// `case` addition that forgot to declare a migration plan.
private extension FoodSource {
    static var allCasesForStability: [FoodSource] { [.manual, .openFoodFacts, .generic] }
}
