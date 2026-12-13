import Foundation
import SwiftData

/// Portable, versioned copy of every user-data table plus the two UserDefaults lists
/// that change app behaviour. Deliberately decoupled from the SwiftData schema: each
/// model has its own plain DTO, so a later schema version can still read old backups.
/// Relationships travel as ids (log entry → food, ingredient → food).
struct AppBackup: Codable {
    /// Bump only for incompatible format changes; additive optional fields keep the version.
    static let currentFormatVersion = 1

    var formatVersion: Int
    var createdAt: Date
    var appVersion: String?
    var foods: [Food]
    var logEntries: [Log]
    var weights: [Weight]
    var water: [Water]
    var recipes: [SavedRecipe]
    var checkins: [Checkin]
    var settings: Settings?
    var preferences: Preferences

    struct Food: Codable {
        var id: UUID
        var name: String
        var caloriesPer100: Double
        var proteinPer100: Double?
        var carbsPer100: Double?
        var fatPer100: Double?
        var sugarPer100: Double?
        var fiberPer100: Double?
        var saltPer100: Double?
        var baseUnit: String
        var servingOptions: [ServingOption]
        var defaultServingIndex: Int
        var isFavorite: Bool
        var barcode: String?
        var openFoodFactsId: String?
        var catalogId: String?
        var imageURL: String?
        var source: String
        var createdAt: Date
        var updatedAt: Date
    }

    struct Log: Codable {
        var id: UUID
        var foodItemId: UUID?
        var foodName: String
        var servings: Double
        var servingLabel: String?
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var sugar: Double?
        var fiber: Double?
        var salt: Double?
        var mealType: String
        var date: Date
        var createdAt: Date
    }

    struct Weight: Codable {
        var id: UUID
        var weight: Double
        var date: Date
        var note: String?
    }

    struct Water: Codable {
        var id: UUID
        var amountMl: Int
        var date: Date
        var createdAt: Date
    }

    struct SavedRecipe: Codable {
        var id: UUID
        var name: String
        var notes: String?
        var servingsYield: Double
        var isFavorite: Bool
        var totalCalories: Double
        var totalProtein: Double?
        var totalCarbs: Double?
        var totalFat: Double?
        var totalSugar: Double?
        var totalFiber: Double?
        var totalSalt: Double?
        var createdAt: Date
        var lastUsedAt: Date?
        var ingredients: [Ingredient]
    }

    struct Ingredient: Codable {
        var id: UUID
        var foodItemId: UUID?
        var foodName: String
        var servings: Double
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var sugar: Double?
        var fiber: Double?
        var salt: Double?
        var createdAt: Date
    }

    struct Checkin: Codable {
        var id: UUID
        var date: Date
        var statusRaw: String
        var oldTarget: Double
        var suggestedTarget: Double?
        var appliedTarget: Double?
        var reasonCodeRaw: String
        var trendWeight: Double?
        var trendChange14d: Double?
        var avgCaloriesLogged14d: Double?
        var tdeeEstimate: Double?
        var weighingsCount7d: Int
        var logDaysCount7d: Int
        var trendStddev7d: Double?
        var createdAt: Date
    }

    struct Settings: Codable {
        var id: UUID
        var dailyCalorieGoal: Double
        var proteinGoal: Double?
        var carbsGoal: Double?
        var fatGoal: Double?
        var useKilojoules: Bool
        var healthKitSyncEnabled: Bool
        var healthKitLastSync: Date?
        var adaptiveModeEnabled: Bool
        var sexRaw: String?
        var birthYear: Int?
        var heightCm: Double?
        var goalModeRaw: String?
        var weeklyRateKg: Double?
        var targetWeightKg: Double?
        var initialTDEE: Double?
        var tdeeSourceRaw: String?
        var tdeeLastRecalibratedAt: Date?
        var lastStaticGoal: Double?
        var hasSeenOnboarding: Bool
        var wantsLoggingReminder: Bool
        var loggingReminderHour: Int?
        var wantsCheckinReminder: Bool
        var dailyWaterGoalMl: Int
        var adaptiveBannerDismissedAt: Date?
    }

    struct Preferences: Codable {
        var dismissedHealthWeights: [String]
        var dismissedRecipeCombos: String?
        /// Added after format 1 shipped; optional so older backups still decode.
        var incompleteDays: [String]?
        /// Fasting history + plan (App Group JSON) and food-emoji overrides.
        /// Optional: older backups simply leave both untouched on restore.
        var fastingState: Data?
        var foodEmojiOverrides: String?
        var fastingCardVisible: Bool?
        var weeklyRecapEnabled: Bool?
        var appearance: String?
    }

    /// Counts shown in the restore preview.
    struct Summary: Equatable {
        var createdAt: Date
        var logEntries: Int
        var weights: Int
        var foods: Int
        var recipes: Int
        var water: Int
        var checkins: Int
    }

    var summary: Summary {
        Summary(
            createdAt: createdAt,
            logEntries: logEntries.count,
            weights: weights.count,
            foods: foods.count,
            recipes: recipes.count,
            water: water.count,
            checkins: checkins.count
        )
    }
}

enum BackupError: LocalizedError, Equatable {
    case unreadable
    case newerFormat(Int)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Die Datei ist kein gültiges GabrielFuel-Backup."
        case .newerFormat:
            return "Dieses Backup stammt aus einer neueren App-Version. Bitte aktualisiere GabrielFuel."
        }
    }
}

/// Builds, reads and restores `AppBackup` files, and keeps the rotating automatic copies.
@MainActor
enum BackupService {
    static let dismissedCombosKey = "dismissedRecipeCombos"
    static let lastAutoBackupKey = "lastAutomaticBackupAt"
    static let autoBackupInterval: TimeInterval = 7 * 24 * 3600
    static let keptBackupsPerKind = 4

    enum Kind: String {
        /// Weekly copy written on app start.
        case automatic = "Auto"
        /// Copy of the current data taken right before a restore replaces it.
        case beforeRestore = "Vor-Wiederherstellung"
    }

    // MARK: Export

    static func makeBackup(
        context: ModelContext,
        defaults: UserDefaults = .standard,
        sharedDefaults: UserDefaults? = UserDefaults(suiteName: FastingStore.appGroup),
        now: Date = Date()
    ) throws -> AppBackup {
        // Sorted by id so exporting the same data twice gives the same file.
        let foods = try context.fetch(FetchDescriptor<FoodItem>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let logs = try context.fetch(FetchDescriptor<LogEntry>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let weights = try context.fetch(FetchDescriptor<WeightEntry>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let water = try context.fetch(FetchDescriptor<WaterEntry>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let recipes = try context.fetch(FetchDescriptor<Recipe>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let checkins = try context.fetch(FetchDescriptor<WeeklyCheckin>()).sorted { $0.id.uuidString < $1.id.uuidString }
        let settings = try context.fetch(FetchDescriptor<UserSettings>()).first

        return AppBackup(
            formatVersion: AppBackup.currentFormatVersion,
            createdAt: now,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            foods: foods.map { f in
                AppBackup.Food(
                    id: f.id, name: f.name,
                    caloriesPer100: f.caloriesPer100, proteinPer100: f.proteinPer100,
                    carbsPer100: f.carbsPer100, fatPer100: f.fatPer100,
                    sugarPer100: f.sugarPer100, fiberPer100: f.fiberPer100, saltPer100: f.saltPer100,
                    baseUnit: f.baseUnit, servingOptions: f.servingOptions,
                    defaultServingIndex: f.defaultServingIndex, isFavorite: f.isFavorite,
                    barcode: f.barcode, openFoodFactsId: f.openFoodFactsId, catalogId: f.catalogId,
                    imageURL: f.imageURL, source: f.source.rawValue,
                    createdAt: f.createdAt, updatedAt: f.updatedAt
                )
            },
            logEntries: logs.map { e in
                AppBackup.Log(
                    id: e.id, foodItemId: e.foodItem?.id, foodName: e.foodName,
                    servings: e.servings, servingLabel: e.servingLabel, calories: e.calories,
                    protein: e.protein, carbs: e.carbs, fat: e.fat,
                    sugar: e.sugar, fiber: e.fiber, salt: e.salt,
                    mealType: e.mealType.rawValue, date: e.date, createdAt: e.createdAt
                )
            },
            weights: weights.map { AppBackup.Weight(id: $0.id, weight: $0.weight, date: $0.date, note: $0.note) },
            water: water.map { AppBackup.Water(id: $0.id, amountMl: $0.amountMl, date: $0.date, createdAt: $0.createdAt) },
            recipes: recipes.map { r in
                AppBackup.SavedRecipe(
                    id: r.id, name: r.name, notes: r.notes, servingsYield: r.servingsYield,
                    isFavorite: r.isFavorite, totalCalories: r.totalCalories,
                    totalProtein: r.totalProtein, totalCarbs: r.totalCarbs, totalFat: r.totalFat,
                    totalSugar: r.totalSugar, totalFiber: r.totalFiber, totalSalt: r.totalSalt,
                    createdAt: r.createdAt, lastUsedAt: r.lastUsedAt,
                    ingredients: r.ingredients
                        .sorted { $0.id.uuidString < $1.id.uuidString }
                        .map { i in
                            AppBackup.Ingredient(
                                id: i.id, foodItemId: i.foodItem?.id, foodName: i.foodName,
                                servings: i.servings, calories: i.calories,
                                protein: i.protein, carbs: i.carbs, fat: i.fat,
                                sugar: i.sugar, fiber: i.fiber, salt: i.salt,
                                createdAt: i.createdAt
                            )
                        }
                )
            },
            checkins: checkins.map { c in
                AppBackup.Checkin(
                    id: c.id, date: c.date, statusRaw: c.statusRaw, oldTarget: c.oldTarget,
                    suggestedTarget: c.suggestedTarget, appliedTarget: c.appliedTarget,
                    reasonCodeRaw: c.reasonCodeRaw, trendWeight: c.trendWeight,
                    trendChange14d: c.trendChange14d, avgCaloriesLogged14d: c.avgCaloriesLogged14d,
                    tdeeEstimate: c.tdeeEstimate, weighingsCount7d: c.weighingsCount7d,
                    logDaysCount7d: c.logDaysCount7d, trendStddev7d: c.trendStddev7d,
                    createdAt: c.createdAt
                )
            },
            settings: settings.map { s in
                AppBackup.Settings(
                    id: s.id, dailyCalorieGoal: s.dailyCalorieGoal,
                    proteinGoal: s.proteinGoal, carbsGoal: s.carbsGoal, fatGoal: s.fatGoal,
                    useKilojoules: s.useKilojoules, healthKitSyncEnabled: s.healthKitSyncEnabled,
                    healthKitLastSync: s.healthKitLastSync, adaptiveModeEnabled: s.adaptiveModeEnabled,
                    sexRaw: s.sexRaw, birthYear: s.birthYear, heightCm: s.heightCm,
                    goalModeRaw: s.goalModeRaw, weeklyRateKg: s.weeklyRateKg,
                    targetWeightKg: s.targetWeightKg, initialTDEE: s.initialTDEE,
                    tdeeSourceRaw: s.tdeeSourceRaw, tdeeLastRecalibratedAt: s.tdeeLastRecalibratedAt,
                    lastStaticGoal: s.lastStaticGoal, hasSeenOnboarding: s.hasSeenOnboarding,
                    wantsLoggingReminder: s.wantsLoggingReminder,
                    loggingReminderHour: s.loggingReminderHour,
                    wantsCheckinReminder: s.wantsCheckinReminder,
                    dailyWaterGoalMl: s.dailyWaterGoalMl,
                    adaptiveBannerDismissedAt: s.adaptiveBannerDismissedAt
                )
            },
            preferences: AppBackup.Preferences(
                dismissedHealthWeights: defaults.stringArray(forKey: DismissedHealthWeights.storageKey) ?? [],
                dismissedRecipeCombos: defaults.string(forKey: dismissedCombosKey),
                incompleteDays: defaults.stringArray(forKey: IncompleteDays.storageKey) ?? [],
                fastingState: sharedDefaults?.data(forKey: FastingStore.stateKey),
                foodEmojiOverrides: defaults.string(forKey: FoodEmoji.overridesKey),
                fastingCardVisible: defaults.object(forKey: "fastingCardVisible") as? Bool,
                weeklyRecapEnabled: defaults.object(forKey: WeeklyRecap.enabledKey) as? Bool,
                appearance: defaults.string(forKey: AppAppearance.storageKey)
            )
        )
    }

    // MARK: Encoding

    private nonisolated static func makeISOFormatter(fractionalSeconds: Bool) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = fractionalSeconds
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return f
    }

    static func encode(_ backup: AppBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(makeISOFormatter(fractionalSeconds: true).string(from: date))
        }
        return try encoder.encode(backup)
    }

    /// Reads and validates a backup without touching any data.
    static func decode(_ data: Data) throws -> AppBackup {
        // Check the version first so a newer file says so instead of failing as "unreadable".
        struct Header: Decodable { var formatVersion: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
            throw BackupError.unreadable
        }
        guard header.formatVersion >= 1 else {
            throw BackupError.unreadable
        }
        guard header.formatVersion <= AppBackup.currentFormatVersion else {
            throw BackupError.newerFormat(header.formatVersion)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = makeISOFormatter(fractionalSeconds: true).date(from: string)
                ?? makeISOFormatter(fractionalSeconds: false).date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date \(string)")
        }
        do {
            return try decoder.decode(AppBackup.self, from: data)
        } catch {
            throw BackupError.unreadable
        }
    }

    static func fileName(for date: Date, kind: Kind? = nil) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = kind == nil ? "yyyy-MM-dd" : "yyyy-MM-dd-HHmmss"
        let prefix = kind.map { "GabrielFuel-\($0.rawValue)-" } ?? "GabrielFuel-Backup-"
        return prefix + f.string(from: date) + ".json"
    }

    /// Writes a shareable backup into the temporary directory.
    static func exportFile(context: ModelContext, now: Date = Date()) throws -> URL {
        let data = try encode(makeBackup(context: context, now: now))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName(for: now))
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: Restore

    /// Replaces every user-data table with the backup's contents in a single save.
    /// On failure the context is rolled back, so the existing data stays untouched.
    /// Nothing is written to Apple Health.
    static func restore(
        _ backup: AppBackup,
        into context: ModelContext,
        defaults: UserDefaults = .standard,
        sharedDefaults: UserDefaults? = UserDefaults(suiteName: FastingStore.appGroup),
        reloadFasting: Bool = true
    ) throws {
        do {
            // Fetch everything before deleting so no row is deleted twice via the recipe cascade.
            let ingredients = try context.fetch(FetchDescriptor<RecipeIngredient>())
            let recipes = try context.fetch(FetchDescriptor<Recipe>())
            for ingredient in ingredients { context.delete(ingredient) }
            for recipe in recipes { context.delete(recipe) }
            for entry in try context.fetch(FetchDescriptor<LogEntry>()) { context.delete(entry) }
            for food in try context.fetch(FetchDescriptor<FoodItem>()) { context.delete(food) }
            for weight in try context.fetch(FetchDescriptor<WeightEntry>()) { context.delete(weight) }
            for water in try context.fetch(FetchDescriptor<WaterEntry>()) { context.delete(water) }
            for checkin in try context.fetch(FetchDescriptor<WeeklyCheckin>()) { context.delete(checkin) }
            // The settings singleton is updated in place: many views hold it as a
            // binding, and a deleted model would crash them on the next read.
            let existingSettings = try context.fetch(FetchDescriptor<UserSettings>())
            for duplicate in existingSettings.dropFirst() { context.delete(duplicate) }

            var foodsById: [UUID: FoodItem] = [:]
            for f in backup.foods {
                let food = FoodItem(
                    id: f.id, name: f.name, caloriesPer100: f.caloriesPer100, baseUnit: f.baseUnit,
                    proteinPer100: f.proteinPer100, carbsPer100: f.carbsPer100, fatPer100: f.fatPer100,
                    sugarPer100: f.sugarPer100, fiberPer100: f.fiberPer100, saltPer100: f.saltPer100,
                    isFavorite: f.isFavorite, barcode: f.barcode, openFoodFactsId: f.openFoodFactsId,
                    catalogId: f.catalogId, imageURL: f.imageURL,
                    source: FoodSource(rawValue: f.source) ?? .manual
                )
                // The init re-derives serving options; restore the stored ones verbatim.
                food.servingOptions = f.servingOptions
                food.defaultServingIndex = f.defaultServingIndex
                food.createdAt = f.createdAt
                food.updatedAt = f.updatedAt
                context.insert(food)
                foodsById[f.id] = food
            }

            for e in backup.logEntries {
                let entry = LogEntry(
                    id: e.id, foodItem: e.foodItemId.flatMap { foodsById[$0] }, foodName: e.foodName,
                    servings: e.servings, servingLabel: e.servingLabel, calories: e.calories,
                    protein: e.protein, carbs: e.carbs, fat: e.fat,
                    sugar: e.sugar, fiber: e.fiber, salt: e.salt,
                    mealType: MealType(rawValue: e.mealType) ?? .snack, date: e.date
                )
                entry.date = e.date
                entry.createdAt = e.createdAt
                context.insert(entry)
            }

            for w in backup.weights {
                let weight = WeightEntry(id: w.id, weight: w.weight, date: w.date, note: w.note)
                weight.date = w.date
                context.insert(weight)
            }

            for w in backup.water {
                let water = WaterEntry(id: w.id, amountMl: w.amountMl, date: w.date)
                water.date = w.date
                water.createdAt = w.createdAt
                context.insert(water)
            }

            for r in backup.recipes {
                let recipe = Recipe(
                    id: r.id, name: r.name, notes: r.notes, servingsYield: r.servingsYield,
                    isFavorite: r.isFavorite, totalCalories: r.totalCalories,
                    totalProtein: r.totalProtein, totalCarbs: r.totalCarbs, totalFat: r.totalFat,
                    totalSugar: r.totalSugar, totalFiber: r.totalFiber, totalSalt: r.totalSalt
                )
                recipe.createdAt = r.createdAt
                recipe.lastUsedAt = r.lastUsedAt
                context.insert(recipe)
                for i in r.ingredients {
                    let ingredient = RecipeIngredient(
                        id: i.id, foodItem: i.foodItemId.flatMap { foodsById[$0] }, foodName: i.foodName,
                        servings: i.servings, calories: i.calories,
                        protein: i.protein, carbs: i.carbs, fat: i.fat,
                        sugar: i.sugar, fiber: i.fiber, salt: i.salt
                    )
                    ingredient.createdAt = i.createdAt
                    context.insert(ingredient)
                    ingredient.recipe = recipe
                }
            }

            for c in backup.checkins {
                let checkin = WeeklyCheckin(
                    id: c.id, date: c.date,
                    status: CheckinStatus(rawValue: c.statusRaw) ?? .ignored,
                    oldTarget: c.oldTarget, suggestedTarget: c.suggestedTarget,
                    appliedTarget: c.appliedTarget,
                    reasonCode: ReasonCode(rawValue: c.reasonCodeRaw) ?? .trendOnTrack,
                    trendWeight: c.trendWeight, trendChange14d: c.trendChange14d,
                    avgCaloriesLogged14d: c.avgCaloriesLogged14d, tdeeEstimate: c.tdeeEstimate,
                    weighingsCount7d: c.weighingsCount7d, logDaysCount7d: c.logDaysCount7d,
                    trendStddev7d: c.trendStddev7d
                )
                // Keep raw strings verbatim, even ones this version doesn't know.
                checkin.statusRaw = c.statusRaw
                checkin.reasonCodeRaw = c.reasonCodeRaw
                checkin.date = c.date
                checkin.createdAt = c.createdAt
                context.insert(checkin)
            }

            if let s = backup.settings {
                let settings: UserSettings
                if let existing = existingSettings.first {
                    settings = existing
                } else {
                    settings = UserSettings()
                    context.insert(settings)
                }
                settings.id = s.id
                settings.dailyCalorieGoal = s.dailyCalorieGoal
                settings.proteinGoal = s.proteinGoal
                settings.carbsGoal = s.carbsGoal
                settings.fatGoal = s.fatGoal
                settings.useKilojoules = s.useKilojoules
                settings.healthKitSyncEnabled = s.healthKitSyncEnabled
                settings.healthKitLastSync = s.healthKitLastSync
                settings.adaptiveModeEnabled = s.adaptiveModeEnabled
                settings.sexRaw = s.sexRaw
                settings.birthYear = s.birthYear
                settings.heightCm = s.heightCm
                settings.goalModeRaw = s.goalModeRaw
                settings.weeklyRateKg = s.weeklyRateKg
                settings.targetWeightKg = s.targetWeightKg
                settings.initialTDEE = s.initialTDEE
                settings.tdeeSourceRaw = s.tdeeSourceRaw
                settings.tdeeLastRecalibratedAt = s.tdeeLastRecalibratedAt
                settings.lastStaticGoal = s.lastStaticGoal
                settings.hasSeenOnboarding = s.hasSeenOnboarding
                settings.wantsLoggingReminder = s.wantsLoggingReminder
                settings.loggingReminderHour = s.loggingReminderHour
                settings.wantsCheckinReminder = s.wantsCheckinReminder
                settings.dailyWaterGoalMl = s.dailyWaterGoalMl
                settings.adaptiveBannerDismissedAt = s.adaptiveBannerDismissedAt
            }

            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        defaults.set(backup.preferences.dismissedHealthWeights, forKey: DismissedHealthWeights.storageKey)
        if let combos = backup.preferences.dismissedRecipeCombos {
            defaults.set(combos, forKey: dismissedCombosKey)
        } else {
            defaults.removeObject(forKey: dismissedCombosKey)
        }
        defaults.set(backup.preferences.incompleteDays ?? [], forKey: IncompleteDays.storageKey)
        if let emoji = backup.preferences.foodEmojiOverrides {
            defaults.set(emoji, forKey: FoodEmoji.overridesKey)
        } else {
            defaults.removeObject(forKey: FoodEmoji.overridesKey)
        }
        if let fastingCardVisible = backup.preferences.fastingCardVisible {
            defaults.set(fastingCardVisible, forKey: "fastingCardVisible")
        }
        if let weeklyRecapEnabled = backup.preferences.weeklyRecapEnabled {
            defaults.set(weeklyRecapEnabled, forKey: WeeklyRecap.enabledKey)
        }
        if let appearance = backup.preferences.appearance {
            defaults.set(appearance, forKey: AppAppearance.storageKey)
        }
        // Drop any pre-restore widget water outbox taps so old taps don't leak into restored data.
        WaterOutboxStore(directoryURL: reloadFasting ? AppGroupConfig.waterOutboxDirectory : nil, defaults: sharedDefaults).clearAll()
        if let fasting = backup.preferences.fastingState, FastingStore.isValidState(fasting) {
            sharedDefaults?.set(fasting, forKey: FastingStore.stateKey)
            if reloadFasting { FastingStore.shared.reloadFromStorage() }
        }
    }

    /// Saves a copy of the current data, then restores `backup`. If the safety copy
    /// can't be written, nothing is replaced.
    @discardableResult
    static func replaceCurrentData(
        with backup: AppBackup,
        context: ModelContext,
        directory: URL = defaultDirectory,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) throws -> URL {
        let safetyCopy = try writeRotatingCopy(
            kind: .beforeRestore, context: context, directory: directory, defaults: defaults, now: now
        )
        try restore(backup, into: context, defaults: defaults)
        return safetyCopy
    }

    // MARK: Automatic copies

    /// `Documents/Backups` — visible in the Files app under "Auf meinem iPhone".
    nonisolated static var defaultDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups", isDirectory: true)
    }

    /// Writes a copy into `directory` and deletes the oldest copies of the same kind
    /// beyond `keptBackupsPerKind`.
    @discardableResult
    static func writeRotatingCopy(
        kind: Kind,
        context: ModelContext,
        directory: URL = defaultDirectory,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try encode(makeBackup(context: context, defaults: defaults, now: now))
        let url = directory.appendingPathComponent(fileName(for: now, kind: kind))
        try data.write(to: url, options: .atomic)

        // File names sort chronologically, so the oldest come first.
        let prefix = "GabrielFuel-\(kind.rawValue)-"
        let copies = try fm.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }
            .sorted()
        for name in copies.dropLast(keptBackupsPerKind) {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
        return url
    }

    /// Writes the weekly automatic copy when the last one is at least 7 days old.
    /// Skips an empty store, so a wiped app never rotates good backups away.
    @discardableResult
    static func runAutomaticBackupIfDue(
        context: ModelContext,
        directory: URL = defaultDirectory,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) -> URL? {
        if let last = defaults.object(forKey: lastAutoBackupKey) as? Date,
           now.timeIntervalSince(last) < autoBackupInterval {
            return nil
        }
        let hasData = ((try? context.fetchCount(FetchDescriptor<LogEntry>())) ?? 0) > 0
            || ((try? context.fetchCount(FetchDescriptor<WeightEntry>())) ?? 0) > 0
        guard hasData else { return nil }
        guard let url = try? writeRotatingCopy(
            kind: .automatic, context: context, directory: directory, defaults: defaults, now: now
        ) else { return nil }
        defaults.set(now, forKey: lastAutoBackupKey)
        return url
    }
}
