import XCTest
import SwiftData
@testable import GabrielFuel

/// Tests for the entry-CRUD helpers backing the weight edit/delete and water undo
/// features (2026-06-01). Covers the same-day upsert rule (fixes the duplicate
/// weight-entry bug) and the water day-filtering used by the undo list.
final class EntryStoreTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        return ModelContext(container)
    }

    // MARK: - WeightEntryStore.sameDayEntry

    func test_sameDayEntry_findsEntryLoggedSameDay() {
        let today = Date()
        let e = WeightEntry(weight: 80, date: today)
        let found = WeightEntryStore.sameDayEntry(in: [e], on: today)
        XCTAssertEqual(found?.id, e.id)
    }

    func test_sameDayEntry_nilWhenNoEntryThatDay() {
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        let e = WeightEntry(weight: 80, date: yesterday)
        XCTAssertNil(WeightEntryStore.sameDayEntry(in: [e], on: today))
    }

    func test_sameDayEntry_ignoresTimeOfDay() {
        let cal = Calendar.current
        let morning = cal.date(bySettingHour: 7, minute: 0, second: 0, of: Date())!
        let evening = cal.date(bySettingHour: 22, minute: 30, second: 0, of: Date())!
        let e = WeightEntry(weight: 80, date: morning)
        XCTAssertNotNil(WeightEntryStore.sameDayEntry(in: [e], on: evening),
                        "an entry and a save later the same day must match regardless of time")
    }

    // MARK: - WeightEntryStore.upsert

    func test_upsert_updatesSameDayEntryInsteadOfDuplicating() throws {
        let ctx = try makeContext()
        let today = Date()
        let existing = WeightEntry(weight: 80, date: today)
        ctx.insert(existing)
        let all = try ctx.fetch(FetchDescriptor<WeightEntry>())

        let result = WeightEntryStore.upsert(weight: 84.2, note: "test", date: today,
                                             in: ctx, existing: all)

        XCTAssertTrue(result.didUpdate, "saving on a day that already has an entry must update it")
        XCTAssertEqual(result.entry.id, existing.id)
        let after = try ctx.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(after.count, 1, "same-day save must update, not duplicate")
        XCTAssertEqual(after.first?.weight ?? 0, 84.2, accuracy: 0.001)
        XCTAssertEqual(after.first?.note, "test")
    }

    func test_upsert_insertsWhenNoEntryThatDay() throws {
        let ctx = try makeContext()
        let today = Date()
        let all = try ctx.fetch(FetchDescriptor<WeightEntry>())
        let result = WeightEntryStore.upsert(weight: 79.5, note: nil, date: today,
                                             in: ctx, existing: all)
        XCTAssertFalse(result.didUpdate)
        let after = try ctx.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(after.count, 1)
        XCTAssertEqual(after.first?.weight ?? 0, 79.5, accuracy: 0.001)
    }

    func test_upsert_differentDayDoesNotClobber() throws {
        let ctx = try makeContext()
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        ctx.insert(WeightEntry(weight: 80, date: yesterday))
        let all = try ctx.fetch(FetchDescriptor<WeightEntry>())
        _ = WeightEntryStore.upsert(weight: 81, note: nil, date: today, in: ctx, existing: all)
        let after = try ctx.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(after.count, 2, "a new day must create a separate entry")
    }

    // MARK: - WaterEntryStore

    func test_waterEntries_onDate_filtersByDay() {
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        let a = WaterEntry(amountMl: 200, date: today)
        let b = WaterEntry(amountMl: 500, date: today)
        let c = WaterEntry(amountMl: 300, date: yesterday)
        let todays = WaterEntryStore.entries(on: today, in: [a, b, c])
        XCTAssertEqual(todays.count, 2)
        XCTAssertEqual(WaterEntryStore.total(on: today, in: [a, b, c]), 700)
    }

    func test_waterTotal_zeroWhenNoEntries() {
        XCTAssertEqual(WaterEntryStore.total(on: Date(), in: []), 0)
    }
}

/// Regression: deleting a Health-imported weigh-in in the app used to be undone
/// on the next foreground pass, because the import only skipped days that still
/// had a local entry.
final class HealthWeightImportTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suite = "HealthWeightImportTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func day(_ offset: Int, hour: Int = 7) -> Date {
        let cal = Calendar.current
        let base = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date()))!
        return cal.date(bySettingHour: hour, minute: 0, second: 0, of: base)!
    }

    func test_deletedWeighIn_isNotReimported() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        let health = [HealthWeightSample(weight: 82.4, date: day(-1))]

        XCTAssertEqual(WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed).count, 1,
                       "an unknown Health weigh-in on an empty day imports")

        // User deletes the imported row → the day is empty again.
        dismissed.dismiss(weight: 82.4, on: day(-1))
        XCTAssertTrue(WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed).isEmpty,
                      "the deleted weigh-in must not come back on the next import")
    }

    func test_newMeasurementOnDismissedDay_stillImports() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        dismissed.dismiss(weight: 82.4, on: day(-1))
        let health = [HealthWeightSample(weight: 82.4, date: day(-1, hour: 7)),
                      HealthWeightSample(weight: 81.9, date: day(-1, hour: 20))]
        let imports = WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed)
        XCTAssertEqual(imports.map(\.weight), [81.9], "a different, newer weigh-in that day is real new data")
    }

    func test_dismissedLatestSample_doesNotFallBackToOlderSameDaySample() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        dismissed.dismiss(weight: 81.9, on: day(-1))
        let health = [HealthWeightSample(weight: 82.4, date: day(-1, hour: 7)),
                      HealthWeightSample(weight: 81.9, date: day(-1, hour: 20))]
        XCTAssertTrue(WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed).isEmpty,
                      "deleting the day's weight must not resurrect the morning sample in its place")
    }

    func test_import_skipsLocallyCoveredDays_andKeepsMorningPerDay() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        let cal = Calendar.current
        let health = [HealthWeightSample(weight: 80.0, date: day(-2)),
                      HealthWeightSample(weight: 81.0, date: day(-1, hour: 7)),
                      HealthWeightSample(weight: 80.6, date: day(-1, hour: 21))]
        let imports = WeightEntryStore.healthKitImports(
            from: health, localDays: [cal.startOfDay(for: day(-2))], dismissed: dismissed
        )
        XCTAssertEqual(imports.map(\.weight), [81.0], "the morning sample is the comparable one")
    }

    func test_dismissals_olderThanRetention_arePruned() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        dismissed.dismiss(weight: 90, on: day(-40))
        dismissed.dismiss(weight: 82, on: day(-1))   // write triggers pruning
        XCTAssertFalse(dismissed.contains(weight: 90, on: day(-40)))
        XCTAssertTrue(dismissed.contains(weight: 82, on: day(-1)))
    }
}

/// Regression: HomeViewModel captured "today" once, so an app left open
/// overnight kept logging the next morning's meals onto yesterday.
final class HomeViewModelDayRolloverTests: XCTestCase {

    private func date(_ dayOffset: Int, hour: Int) -> Date {
        let cal = Calendar.current
        let base = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Date()))!
        return cal.date(bySettingHour: hour, minute: 0, second: 0, of: base)!
    }

    func test_viewingToday_followsCalendarAfterMidnight() {
        let vm = HomeViewModel(now: date(-1, hour: 23))
        vm.syncWithCurrentDay(now: date(0, hour: 7))
        XCTAssertTrue(Calendar.current.isDate(vm.selectedDate, inSameDayAs: date(0, hour: 7)),
                      "a Home left on 'today' must roll over to the new day")
    }

    func test_browsedPastDay_isKeptAfterMidnight() {
        let vm = HomeViewModel(now: date(-1, hour: 23))
        vm.previousDay()   // user deliberately looks at the day before
        let browsed = vm.selectedDate
        vm.syncWithCurrentDay(now: date(0, hour: 7))
        XCTAssertEqual(vm.selectedDate, browsed)
    }

    func test_sameDay_sync_isNoOp() {
        let vm = HomeViewModel(now: date(0, hour: 7))
        let before = vm.selectedDate
        vm.syncWithCurrentDay(now: date(0, hour: 22))
        XCTAssertEqual(vm.selectedDate, before)
    }

    func test_rollsOverAgain_onFollowingMidnight() {
        let vm = HomeViewModel(now: date(-2, hour: 23))
        vm.syncWithCurrentDay(now: date(-1, hour: 8))
        vm.syncWithCurrentDay(now: date(0, hour: 8))
        XCTAssertTrue(Calendar.current.isDate(vm.selectedDate, inSameDayAs: date(0, hour: 8)))
    }
}

/// Backup & restore: a full export → import round trip, rejection of unreadable or
/// newer files, the safety copy before replacing, and the weekly rotating copies.
@MainActor
final class BackupServiceTests: XCTestCase {

    private var directory: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupTests-\(UUID().uuidString)", isDirectory: true)
        suiteName = "BackupServiceTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return ModelContext(try ModelContainer(for: schema, configurations: config))
    }

    private let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))

    /// One of everything, with links between them and non-default settings.
    private func seedFullData(into context: ModelContext) throws -> (food: FoodItem, entry: LogEntry) {
        let food = FoodItem(
            name: "Haferflocken", caloriesPer100: 370, proteinPer100: 13, carbsPer100: 59, fatPer100: 7,
            sugarPer100: 1, fiberPer100: 10, saltPer100: 0.02,
            servingOptions: [ServingOption(name: "Portion", gramEquivalent: 50)],
            defaultServingIndex: 1, isFavorite: true, barcode: "4000000000000",
            catalogId: "C123", source: .generic
        )
        context.insert(food)
        let entry = LogEntry(
            foodItem: food, foodName: "Haferflocken", servings: 1.5, servingLabel: "Portion",
            calories: 277.5, protein: 9.75, carbs: 44.25, fat: 5.25, sugar: 0.75, fiber: 7.5, salt: 0.015,
            mealType: .breakfast, date: day
        )
        context.insert(entry)
        context.insert(LogEntry(foodName: "Schnell", calories: 300, mealType: .snack, date: day))
        context.insert(WeightEntry(weight: 81.4, date: day, note: "morgens"))
        context.insert(WaterEntry(amountMl: 500, date: day))

        let recipe = Recipe(name: "Frühstück", notes: "nach dem Training", servingsYield: 2, isFavorite: true)
        context.insert(recipe)
        let linked = RecipeIngredient(foodItem: food, foodName: "Haferflocken", servings: 1,
                                      calories: 185, protein: 6.5, carbs: 29.5, fat: 3.5,
                                      sugar: 0.5, fiber: 5.0, salt: 0.01)
        let loose = RecipeIngredient(foodName: "Milch", servings: 1, calories: 130, sugar: 4.8)
        for ingredient in [linked, loose] {
            context.insert(ingredient)
            ingredient.recipe = recipe
        }
        recipe.recomputeTotals()
        recipe.lastUsedAt = day

        context.insert(WeeklyCheckin(
            date: day, status: .applied, oldTarget: 2100, suggestedTarget: 2000, appliedTarget: 2000,
            reasonCode: .adherenceGap, trendWeight: 81.2, trendChange14d: -0.9,
            avgCaloriesLogged14d: 1900, tdeeEstimate: 2450, weighingsCount7d: 6, logDaysCount7d: 7,
            trendStddev7d: 0.3
        ))

        let settings = UserSettings(dailyCalorieGoal: 2000, proteinGoal: 150, useKilojoules: true,
                                    healthKitSyncEnabled: true, adaptiveModeEnabled: true,
                                    hasSeenOnboarding: true)
        settings.sexRaw = "male"
        settings.birthYear = 1990
        settings.heightCm = 182
        settings.goalModeRaw = "cut"
        settings.weeklyRateKg = -0.5
        settings.initialTDEE = 2500
        settings.loggingReminderHour = 20
        settings.wantsCheckinReminder = true
        settings.dailyWaterGoalMl = 2500
        context.insert(settings)
        try context.save()

        defaults.set(["1790000000|8140"], forKey: DismissedHealthWeights.storageKey)
        defaults.set("{\"a\":1}", forKey: BackupService.dismissedCombosKey)
        return (food, entry)
    }

    func test_exportThenRestore_reproducesEveryTableAndLink() throws {
        let source = try makeContext()
        let (food, entry) = try seedFullData(into: source)
        let now = Date(timeIntervalSince1970: 1_790_100_000)
        let data = try BackupService.encode(BackupService.makeBackup(context: source, defaults: defaults, now: now))

        // The target has its own, different data that must be replaced.
        let target = try makeContext()
        target.insert(LogEntry(foodName: "Alt", calories: 999, mealType: .dinner))
        target.insert(WeightEntry(weight: 90))
        let oldSettings = UserSettings(dailyCalorieGoal: 2500)
        target.insert(oldSettings)
        try target.save()
        let targetDefaults = UserDefaults(suiteName: suiteName + "-target")!
        defer { targetDefaults.removePersistentDomain(forName: suiteName + "-target") }

        try BackupService.restore(BackupService.decode(data), into: target, defaults: targetDefaults)

        let logs = try target.fetch(FetchDescriptor<LogEntry>())
        XCTAssertEqual(logs.count, 2)
        XCTAssertFalse(logs.contains { $0.foodName == "Alt" }, "old data must be replaced")
        let restoredEntry = try XCTUnwrap(logs.first { $0.id == entry.id })
        XCTAssertEqual(restoredEntry.foodItem?.id, food.id, "log → food link survives")
        XCTAssertEqual(restoredEntry.servingLabel, "Portion")
        XCTAssertEqual(restoredEntry.salt, 0.015)
        XCTAssertEqual(restoredEntry.date, day)

        let restoredFood = try XCTUnwrap(try target.fetch(FetchDescriptor<FoodItem>()).first)
        XCTAssertEqual(restoredFood.servingOptions.map(\.name), ["g", "Portion"])
        XCTAssertEqual(restoredFood.defaultServingIndex, 1)
        XCTAssertEqual(restoredFood.source, .generic)
        XCTAssertEqual(restoredFood.catalogId, "C123")

        let recipe = try XCTUnwrap(try target.fetch(FetchDescriptor<Recipe>()).first)
        XCTAssertEqual(recipe.ingredients.count, 2)
        let restoredLinked = try XCTUnwrap(recipe.ingredients.first { $0.foodName == "Haferflocken" })
        XCTAssertEqual(restoredLinked.foodItem?.id, food.id)
        XCTAssertEqual(restoredLinked.fiber ?? -1, 5.0, accuracy: 0.001)
        XCTAssertEqual(recipe.totalCalories, 315)
        XCTAssertEqual(recipe.totalSugar ?? -1, 5.3, accuracy: 0.001)
        XCTAssertEqual(recipe.totalFiber ?? -1, 5.0, accuracy: 0.001)
        XCTAssertEqual(recipe.totalSalt ?? -1, 0.01, accuracy: 0.001)

        let weights = try target.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(weights.map(\.weight), [81.4])
        XCTAssertEqual(weights.first?.note, "morgens")
        XCTAssertEqual(try target.fetchCount(FetchDescriptor<WaterEntry>()), 1)
        let checkin = try XCTUnwrap(try target.fetch(FetchDescriptor<WeeklyCheckin>()).first)
        XCTAssertEqual(checkin.reasonCode, .adherenceGap)
        XCTAssertEqual(checkin.tdeeEstimate, 2450)

        // Settings are updated in place: views holding the singleton keep a live object.
        let settings = try target.fetch(FetchDescriptor<UserSettings>())
        XCTAssertEqual(settings.count, 1)
        XCTAssertTrue(settings.first === oldSettings)
        XCTAssertEqual(oldSettings.dailyCalorieGoal, 2000)
        XCTAssertEqual(oldSettings.goalModeRaw, "cut")
        XCTAssertEqual(oldSettings.initialTDEE, 2500)
        XCTAssertEqual(oldSettings.loggingReminderHour, 20)
        XCTAssertTrue(oldSettings.useKilojoules)

        XCTAssertEqual(targetDefaults.stringArray(forKey: DismissedHealthWeights.storageKey), ["1790000000|8140"])
        XCTAssertEqual(targetDefaults.string(forKey: BackupService.dismissedCombosKey), "{\"a\":1}")

        // Exporting the restored store gives back the identical file.
        let again = try BackupService.encode(BackupService.makeBackup(context: target, defaults: targetDefaults, now: now))
        XCTAssertEqual(String(decoding: again, as: UTF8.self), String(decoding: data, as: UTF8.self))
    }

    func test_decode_rejectsGarbageAndNewerVersions() throws {
        XCTAssertThrowsError(try BackupService.decode(Data("kein json".utf8))) {
            XCTAssertEqual($0 as? BackupError, .unreadable)
        }
        XCTAssertThrowsError(try BackupService.decode(Data(#"{"formatVersion":1}"#.utf8))) {
            XCTAssertEqual($0 as? BackupError, .unreadable, "missing tables are not a valid backup")
        }
        XCTAssertThrowsError(try BackupService.decode(Data(#"{"formatVersion":2}"#.utf8))) {
            XCTAssertEqual($0 as? BackupError, .newerFormat(2))
        }
    }

    func test_replaceCurrentData_savesSafetyCopyOfOldDataFirst() throws {
        let context = try makeContext()
        context.insert(LogEntry(foodName: "Vorher", calories: 400, mealType: .lunch))
        try context.save()
        let empty = AppBackup(
            formatVersion: 1, createdAt: Date(), appVersion: nil, foods: [], logEntries: [], weights: [],
            water: [], recipes: [], checkins: [], settings: nil,
            preferences: .init(dismissedHealthWeights: [], dismissedRecipeCombos: nil)
        )

        let safety = try BackupService.replaceCurrentData(
            with: empty, context: context, directory: directory, defaults: defaults
        )

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LogEntry>()), 0)
        XCTAssertTrue(safety.lastPathComponent.hasPrefix("GabrielFuel-Vor-Wiederherstellung-"))
        let saved = try BackupService.decode(Data(contentsOf: safety))
        XCTAssertEqual(saved.logEntries.map(\.foodName), ["Vorher"])
    }

    func test_rotation_keepsNewestFourPerKind() throws {
        let context = try makeContext()
        context.insert(WeightEntry(weight: 80))
        try context.save()
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        for week in 0..<6 {
            try BackupService.writeRotatingCopy(
                kind: .automatic, context: context, directory: directory, defaults: defaults,
                now: start.addingTimeInterval(Double(week) * 7 * 86_400)
            )
        }
        try BackupService.writeRotatingCopy(kind: .beforeRestore, context: context,
                                            directory: directory, defaults: defaults, now: start)

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let automatic = files.filter { $0.hasPrefix("GabrielFuel-Auto-") }.sorted()
        XCTAssertEqual(automatic.count, 4)
        XCTAssertEqual(automatic.first, BackupService.fileName(for: start.addingTimeInterval(2 * 7 * 86_400), kind: .automatic))
        XCTAssertEqual(files.filter { $0.hasPrefix("GabrielFuel-Vor-Wiederherstellung-") }.count, 1,
                       "rotation of automatic copies never touches safety copies")
    }

    func test_backup_carriesFastingHistoryAndEmojiOverrides() throws {
        let source = try makeContext()
        _ = try seedFullData(into: source)
        let shared = UserDefaults(suiteName: suiteName + "-shared")!
        let targetShared = UserDefaults(suiteName: suiteName + "-shared-target")!
        let targetDefaults = UserDefaults(suiteName: suiteName + "-target2")!
        defer {
            for name in ["-shared", "-shared-target", "-target2"] {
                UserDefaults().removePersistentDomain(forName: suiteName + name)
            }
        }
        let fasting = Data(#"{"history":[],"planHours":18}"#.utf8)
        shared.set(fasting, forKey: FastingStore.stateKey)
        defaults.set(#"{"banane":"🍌"}"#, forKey: FoodEmoji.overridesKey)

        let data = try BackupService.encode(BackupService.makeBackup(context: source, defaults: defaults,
                                                                      sharedDefaults: shared))
        try BackupService.restore(BackupService.decode(data), into: try makeContext(), defaults: targetDefaults,
                                  sharedDefaults: targetShared, reloadFasting: false)

        XCTAssertEqual(targetShared.data(forKey: FastingStore.stateKey), fasting)
        XCTAssertEqual(targetDefaults.string(forKey: FoodEmoji.overridesKey), #"{"banane":"🍌"}"#)
    }

    func test_restore_ignoresUnreadableFastingState() throws {
        let source = try makeContext()
        _ = try seedFullData(into: source)
        let shared = UserDefaults(suiteName: suiteName + "-shared-bad")!
        let targetShared = UserDefaults(suiteName: suiteName + "-shared-bad-target")!
        defer {
            for name in ["-shared-bad", "-shared-bad-target"] {
                UserDefaults().removePersistentDomain(forName: suiteName + name)
            }
        }
        shared.set(Data("not a fasting state".utf8), forKey: FastingStore.stateKey)
        let good = Data(#"{"history":[],"planHours":16}"#.utf8)
        targetShared.set(good, forKey: FastingStore.stateKey)

        let data = try BackupService.encode(BackupService.makeBackup(context: source, defaults: defaults,
                                                                      sharedDefaults: shared))
        try BackupService.restore(BackupService.decode(data), into: try makeContext(), defaults: defaults,
                                  sharedDefaults: targetShared, reloadFasting: false)

        XCTAssertEqual(targetShared.data(forKey: FastingStore.stateKey), good,
                       "garbage from a backup file must not replace a readable fasting state")
    }

    func test_automaticBackup_runsWeeklyAndSkipsEmptyStore() throws {
        let context = try makeContext()
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        XCTAssertNil(BackupService.runAutomaticBackupIfDue(
            context: context, directory: directory, defaults: defaults, now: start),
            "an empty store must not rotate good backups away")

        context.insert(LogEntry(foodName: "Apfel", calories: 80, mealType: .snack))
        try context.save()
        XCTAssertNotNil(BackupService.runAutomaticBackupIfDue(
            context: context, directory: directory, defaults: defaults, now: start))
        XCTAssertNil(BackupService.runAutomaticBackupIfDue(
            context: context, directory: directory, defaults: defaults, now: start.addingTimeInterval(3 * 86_400)))
        XCTAssertNotNil(BackupService.runAutomaticBackupIfDue(
            context: context, directory: directory, defaults: defaults, now: start.addingTimeInterval(7 * 86_400)))
    }
}
