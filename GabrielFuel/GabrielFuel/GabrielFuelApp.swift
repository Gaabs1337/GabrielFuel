import SwiftUI
import SwiftData
import UserNotifications
import OSLog
import UIKit

// MARK: - Versioned schema & migration plan
//
// SwiftData migrations are explicit and versioned (audit fix I-7, resolved 2026-06-01).
//
// `SchemaV1` is the FROZEN launch baseline (v1.0.0) and `SchemaV2` is the FROZEN v2.0.0
// snapshot (which added `FoodItem.catalogId`, `FoodItem.sugarPer100/fiberPer100/saltPer100`,
// and `LogEntry.sugar/fiber/salt`). Never edit either frozen enum — they exist so
// `AppMigrationPlan` can describe on-disk stores independently of the live model classes.
// SwiftData derives the entity name from the *simple* class name, so `SchemaV2.FoodItem`
// persists as entity "FoodItem", matching both the live `FoodItem` and any v2 store on disk.
//
// `SchemaV3` references the LIVE top-level model types (adding secondary-nutrient snapshots
// `totalSugar/totalFiber/totalSalt` on `Recipe` and `sugar/fiber/salt` on `RecipeIngredient`).
//
// To evolve the schema further (e.g. add a property to UserSettings), follow the same pattern:
//   1. Freeze the OUTGOING shape: convert the current latest enum (`SchemaV3`) from
//      live-referencing into a frozen snapshot by giving it nested `@Model` copies of the
//      live classes exactly as they are now — mirroring how `SchemaV1` and `SchemaV2` are written.
//   2. Add a NEW live-referencing `enum SchemaV4: VersionedSchema` at version (4,0,0).
//   3. Edit the live model class (the actual property add) — the live shape now diverges
//      from the frozen `SchemaV3` (two stages in a plan must never share identical checksums).
//   4. Append a stage to `AppMigrationPlan.stages` between SchemaV3 and SchemaV4.
//      Use `.lightweight(fromVersion:toVersion:)` ONLY when the diff is purely additive
//      optionals, additive properties with defaults, or pure column drops. For property
//      RENAMES, TYPE CHANGES, or value transforms, use `.custom(fromVersion:toVersion:
//      willMigrate:didMigrate:)` with an explicit migration handler — a `.lightweight`
//      stage will silently null the old column on a rename.
//   5. Point `Schema(versionedSchema:)` in `init` (this file) at the new latest schema
//      (`SchemaV4`), and update the schema-pinned test sites in `AuditRegressionTests.swift`.
// A failed migration never triggers an automatic wipe. `PersistentStoreController` preserves
// and snapshots the store, then requires an explicit double-confirmed reset from recovery UI.

/// Frozen snapshot of the v1.0 launch model shapes. IMMUTABLE — see file header.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [
            FoodItem.self,
            LogEntry.self,
            WeightEntry.self,
            UserSettings.self,
            WeeklyCheckin.self,
            WaterEntry.self,
            Recipe.self,
            RecipeIngredient.self
        ]
    }

    @Model
    final class FoodItem {
        var id: UUID
        var name: String
        var caloriesPer100: Double
        var proteinPer100: Double?
        var carbsPer100: Double?
        var fatPer100: Double?
        var baseUnit: String
        var servingOptions: [ServingOption]
        var defaultServingIndex: Int
        var isFavorite: Bool
        var barcode: String?
        var openFoodFactsId: String?
        var imageURL: String?
        var source: FoodSource
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            name: String = "",
            caloriesPer100: Double = 0,
            proteinPer100: Double? = nil,
            carbsPer100: Double? = nil,
            fatPer100: Double? = nil,
            baseUnit: String = "g",
            servingOptions: [ServingOption] = [],
            defaultServingIndex: Int = 0,
            isFavorite: Bool = false,
            barcode: String? = nil,
            openFoodFactsId: String? = nil,
            imageURL: String? = nil,
            source: FoodSource = .manual,
            createdAt: Date = Date(),
            updatedAt: Date = Date()
        ) {
            self.id = id
            self.name = name
            self.caloriesPer100 = caloriesPer100
            self.proteinPer100 = proteinPer100
            self.carbsPer100 = carbsPer100
            self.fatPer100 = fatPer100
            self.baseUnit = baseUnit
            self.servingOptions = servingOptions
            self.defaultServingIndex = defaultServingIndex
            self.isFavorite = isFavorite
            self.barcode = barcode
            self.openFoodFactsId = openFoodFactsId
            self.imageURL = imageURL
            self.source = source
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class LogEntry {
        var id: UUID
        var foodItem: FoodItem?
        var foodName: String
        var servings: Double
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var mealType: MealType
        var servingLabel: String?
        var date: Date
        var createdAt: Date

        init(
            id: UUID = UUID(),
            foodItem: FoodItem? = nil,
            foodName: String = "",
            servings: Double = 1.0,
            calories: Double = 0,
            protein: Double? = nil,
            carbs: Double? = nil,
            fat: Double? = nil,
            mealType: MealType = .breakfast,
            servingLabel: String? = nil,
            date: Date = Date(),
            createdAt: Date = Date()
        ) {
            self.id = id
            self.foodItem = foodItem
            self.foodName = foodName
            self.servings = servings
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.mealType = mealType
            self.servingLabel = servingLabel
            self.date = date
            self.createdAt = createdAt
        }
    }

    @Model
    final class WeightEntry {
        var id: UUID
        var weight: Double
        var date: Date
        var note: String?

        init(id: UUID = UUID(), weight: Double = 0, date: Date = Date(), note: String? = nil) {
            self.id = id
            self.weight = weight
            self.date = date
            self.note = note
        }
    }

    @Model
    final class UserSettings {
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
        var hasSeenOnboarding: Bool = false
        var wantsLoggingReminder: Bool = false
        var loggingReminderHour: Int? = nil
        var wantsCheckinReminder: Bool = false
        var dailyWaterGoalMl: Int = 2000
        var adaptiveBannerDismissedAt: Date? = nil

        init(
            id: UUID = UUID(),
            dailyCalorieGoal: Double = 2000,
            proteinGoal: Double? = nil,
            carbsGoal: Double? = nil,
            fatGoal: Double? = nil,
            useKilojoules: Bool = false,
            healthKitSyncEnabled: Bool = false,
            healthKitLastSync: Date? = nil,
            adaptiveModeEnabled: Bool = false,
            sexRaw: String? = nil,
            birthYear: Int? = nil,
            heightCm: Double? = nil,
            goalModeRaw: String? = nil,
            weeklyRateKg: Double? = nil,
            targetWeightKg: Double? = nil,
            initialTDEE: Double? = nil,
            tdeeSourceRaw: String? = nil,
            tdeeLastRecalibratedAt: Date? = nil,
            lastStaticGoal: Double? = nil,
            hasSeenOnboarding: Bool = false,
            wantsLoggingReminder: Bool = false,
            loggingReminderHour: Int? = nil,
            wantsCheckinReminder: Bool = false,
            dailyWaterGoalMl: Int = 2000,
            adaptiveBannerDismissedAt: Date? = nil
        ) {
            self.id = id
            self.dailyCalorieGoal = dailyCalorieGoal
            self.proteinGoal = proteinGoal
            self.carbsGoal = carbsGoal
            self.fatGoal = fatGoal
            self.useKilojoules = useKilojoules
            self.healthKitSyncEnabled = healthKitSyncEnabled
            self.healthKitLastSync = healthKitLastSync
            self.adaptiveModeEnabled = adaptiveModeEnabled
            self.sexRaw = sexRaw
            self.birthYear = birthYear
            self.heightCm = heightCm
            self.goalModeRaw = goalModeRaw
            self.weeklyRateKg = weeklyRateKg
            self.targetWeightKg = targetWeightKg
            self.initialTDEE = initialTDEE
            self.tdeeSourceRaw = tdeeSourceRaw
            self.tdeeLastRecalibratedAt = tdeeLastRecalibratedAt
            self.lastStaticGoal = lastStaticGoal
            self.hasSeenOnboarding = hasSeenOnboarding
            self.wantsLoggingReminder = wantsLoggingReminder
            self.loggingReminderHour = loggingReminderHour
            self.wantsCheckinReminder = wantsCheckinReminder
            self.dailyWaterGoalMl = dailyWaterGoalMl
            self.adaptiveBannerDismissedAt = adaptiveBannerDismissedAt
        }
    }

    @Model
    final class WeeklyCheckin {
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

        init(
            id: UUID = UUID(),
            date: Date = Date(),
            statusRaw: String = "ignored",
            oldTarget: Double = 0,
            suggestedTarget: Double? = nil,
            appliedTarget: Double? = nil,
            reasonCodeRaw: String = "trendOnTrack",
            trendWeight: Double? = nil,
            trendChange14d: Double? = nil,
            avgCaloriesLogged14d: Double? = nil,
            tdeeEstimate: Double? = nil,
            weighingsCount7d: Int = 0,
            logDaysCount7d: Int = 0,
            trendStddev7d: Double? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.date = date
            self.statusRaw = statusRaw
            self.oldTarget = oldTarget
            self.suggestedTarget = suggestedTarget
            self.appliedTarget = appliedTarget
            self.reasonCodeRaw = reasonCodeRaw
            self.trendWeight = trendWeight
            self.trendChange14d = trendChange14d
            self.avgCaloriesLogged14d = avgCaloriesLogged14d
            self.tdeeEstimate = tdeeEstimate
            self.weighingsCount7d = weighingsCount7d
            self.logDaysCount7d = logDaysCount7d
            self.trendStddev7d = trendStddev7d
            self.createdAt = createdAt
        }
    }

    @Model
    final class WaterEntry {
        var id: UUID
        var amountMl: Int
        var date: Date
        var createdAt: Date

        init(id: UUID = UUID(), amountMl: Int = 0, date: Date = Date(), createdAt: Date = Date()) {
            self.id = id
            self.amountMl = amountMl
            self.date = date
            self.createdAt = createdAt
        }
    }

    @Model
    final class Recipe {
        var id: UUID
        var name: String
        var notes: String?
        var servingsYield: Double
        var isFavorite: Bool
        var totalCalories: Double
        var totalProtein: Double?
        var totalCarbs: Double?
        var totalFat: Double?
        @Relationship(deleteRule: .cascade, inverse: \RecipeIngredient.recipe)
        var ingredients: [RecipeIngredient] = []
        var createdAt: Date
        var lastUsedAt: Date?

        init(
            id: UUID = UUID(),
            name: String = "",
            notes: String? = nil,
            servingsYield: Double = 1,
            isFavorite: Bool = false,
            totalCalories: Double = 0,
            totalProtein: Double? = nil,
            totalCarbs: Double? = nil,
            totalFat: Double? = nil,
            createdAt: Date = Date(),
            lastUsedAt: Date? = nil
        ) {
            self.id = id
            self.name = name
            self.notes = notes
            self.servingsYield = servingsYield
            self.isFavorite = isFavorite
            self.totalCalories = totalCalories
            self.totalProtein = totalProtein
            self.totalCarbs = totalCarbs
            self.totalFat = totalFat
            self.createdAt = createdAt
            self.lastUsedAt = lastUsedAt
        }
    }

    @Model
    final class RecipeIngredient {
        var id: UUID
        var recipe: Recipe?
        var foodItem: FoodItem?
        var foodName: String
        var servings: Double
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var createdAt: Date

        init(
            id: UUID = UUID(),
            foodItem: FoodItem? = nil,
            foodName: String = "",
            servings: Double = 1.0,
            calories: Double = 0,
            protein: Double? = nil,
            carbs: Double? = nil,
            fat: Double? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.foodItem = foodItem
            self.foodName = foodName
            self.servings = servings
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.createdAt = createdAt
        }
    }
}

/// Frozen snapshot of the v2.0.0 model shapes (adds `FoodItem.catalogId`,
/// `FoodItem.sugarPer100/fiberPer100/saltPer100`, and `LogEntry.sugar/fiber/salt` over V1).
/// IMMUTABLE — see file header.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [
            FoodItem.self,
            LogEntry.self,
            WeightEntry.self,
            UserSettings.self,
            WeeklyCheckin.self,
            WaterEntry.self,
            Recipe.self,
            RecipeIngredient.self
        ]
    }

    @Model
    final class FoodItem {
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
        var source: FoodSource
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            name: String = "",
            caloriesPer100: Double = 0,
            proteinPer100: Double? = nil,
            carbsPer100: Double? = nil,
            fatPer100: Double? = nil,
            sugarPer100: Double? = nil,
            fiberPer100: Double? = nil,
            saltPer100: Double? = nil,
            baseUnit: String = "g",
            servingOptions: [ServingOption] = [],
            defaultServingIndex: Int = 0,
            isFavorite: Bool = false,
            barcode: String? = nil,
            openFoodFactsId: String? = nil,
            catalogId: String? = nil,
            imageURL: String? = nil,
            source: FoodSource = .manual,
            createdAt: Date = Date(),
            updatedAt: Date = Date()
        ) {
            self.id = id
            self.name = name
            self.caloriesPer100 = caloriesPer100
            self.proteinPer100 = proteinPer100
            self.carbsPer100 = carbsPer100
            self.fatPer100 = fatPer100
            self.sugarPer100 = sugarPer100
            self.fiberPer100 = fiberPer100
            self.saltPer100 = saltPer100
            self.baseUnit = baseUnit
            self.servingOptions = servingOptions
            self.defaultServingIndex = defaultServingIndex
            self.isFavorite = isFavorite
            self.barcode = barcode
            self.openFoodFactsId = openFoodFactsId
            self.catalogId = catalogId
            self.imageURL = imageURL
            self.source = source
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class LogEntry {
        var id: UUID
        var foodItem: FoodItem?
        var foodName: String
        var servings: Double
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var sugar: Double?
        var fiber: Double?
        var salt: Double?
        var mealType: MealType
        var servingLabel: String?
        var date: Date
        var createdAt: Date

        init(
            id: UUID = UUID(),
            foodItem: FoodItem? = nil,
            foodName: String = "",
            servings: Double = 1.0,
            calories: Double = 0,
            protein: Double? = nil,
            carbs: Double? = nil,
            fat: Double? = nil,
            sugar: Double? = nil,
            fiber: Double? = nil,
            salt: Double? = nil,
            mealType: MealType = .breakfast,
            servingLabel: String? = nil,
            date: Date = Date(),
            createdAt: Date = Date()
        ) {
            self.id = id
            self.foodItem = foodItem
            self.foodName = foodName
            self.servings = servings
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.sugar = sugar
            self.fiber = fiber
            self.salt = salt
            self.mealType = mealType
            self.servingLabel = servingLabel
            self.date = date
            self.createdAt = createdAt
        }
    }

    @Model
    final class WeightEntry {
        var id: UUID
        var weight: Double
        var date: Date
        var note: String?

        init(id: UUID = UUID(), weight: Double = 0, date: Date = Date(), note: String? = nil) {
            self.id = id
            self.weight = weight
            self.date = date
            self.note = note
        }
    }

    @Model
    final class UserSettings {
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
        var hasSeenOnboarding: Bool = false
        var wantsLoggingReminder: Bool = true
        var loggingReminderHour: Int? = 19
        var wantsCheckinReminder: Bool = false
        var dailyWaterGoalMl: Int = 2000
        var adaptiveBannerDismissedAt: Date? = nil

        init(
            id: UUID = UUID(),
            dailyCalorieGoal: Double = 2000,
            proteinGoal: Double? = nil,
            carbsGoal: Double? = nil,
            fatGoal: Double? = nil,
            useKilojoules: Bool = false,
            healthKitSyncEnabled: Bool = false,
            healthKitLastSync: Date? = nil,
            adaptiveModeEnabled: Bool = false,
            sexRaw: String? = nil,
            birthYear: Int? = nil,
            heightCm: Double? = nil,
            goalModeRaw: String? = nil,
            weeklyRateKg: Double? = nil,
            targetWeightKg: Double? = nil,
            initialTDEE: Double? = nil,
            tdeeSourceRaw: String? = nil,
            tdeeLastRecalibratedAt: Date? = nil,
            lastStaticGoal: Double? = nil,
            hasSeenOnboarding: Bool = false,
            wantsLoggingReminder: Bool = true,
            loggingReminderHour: Int? = 19,
            wantsCheckinReminder: Bool = false,
            dailyWaterGoalMl: Int = 2000,
            adaptiveBannerDismissedAt: Date? = nil
        ) {
            self.id = id
            self.dailyCalorieGoal = dailyCalorieGoal
            self.proteinGoal = proteinGoal
            self.carbsGoal = carbsGoal
            self.fatGoal = fatGoal
            self.useKilojoules = useKilojoules
            self.healthKitSyncEnabled = healthKitSyncEnabled
            self.healthKitLastSync = healthKitLastSync
            self.adaptiveModeEnabled = adaptiveModeEnabled
            self.sexRaw = sexRaw
            self.birthYear = birthYear
            self.heightCm = heightCm
            self.goalModeRaw = goalModeRaw
            self.weeklyRateKg = weeklyRateKg
            self.targetWeightKg = targetWeightKg
            self.initialTDEE = initialTDEE
            self.tdeeSourceRaw = tdeeSourceRaw
            self.tdeeLastRecalibratedAt = tdeeLastRecalibratedAt
            self.lastStaticGoal = lastStaticGoal
            self.hasSeenOnboarding = hasSeenOnboarding
            self.wantsLoggingReminder = wantsLoggingReminder
            self.loggingReminderHour = loggingReminderHour
            self.wantsCheckinReminder = wantsCheckinReminder
            self.dailyWaterGoalMl = dailyWaterGoalMl
            self.adaptiveBannerDismissedAt = adaptiveBannerDismissedAt
        }
    }

    @Model
    final class WeeklyCheckin {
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

        init(
            id: UUID = UUID(),
            date: Date = Date(),
            statusRaw: String = "ignored",
            oldTarget: Double = 0,
            suggestedTarget: Double? = nil,
            appliedTarget: Double? = nil,
            reasonCodeRaw: String = "trendOnTrack",
            trendWeight: Double? = nil,
            trendChange14d: Double? = nil,
            avgCaloriesLogged14d: Double? = nil,
            tdeeEstimate: Double? = nil,
            weighingsCount7d: Int = 0,
            logDaysCount7d: Int = 0,
            trendStddev7d: Double? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.date = date
            self.statusRaw = statusRaw
            self.oldTarget = oldTarget
            self.suggestedTarget = suggestedTarget
            self.appliedTarget = appliedTarget
            self.reasonCodeRaw = reasonCodeRaw
            self.trendWeight = trendWeight
            self.trendChange14d = trendChange14d
            self.avgCaloriesLogged14d = avgCaloriesLogged14d
            self.tdeeEstimate = tdeeEstimate
            self.weighingsCount7d = weighingsCount7d
            self.logDaysCount7d = logDaysCount7d
            self.trendStddev7d = trendStddev7d
            self.createdAt = createdAt
        }
    }

    @Model
    final class WaterEntry {
        var id: UUID
        var amountMl: Int
        var date: Date
        var createdAt: Date

        init(id: UUID = UUID(), amountMl: Int = 0, date: Date = Date(), createdAt: Date = Date()) {
            self.id = id
            self.amountMl = amountMl
            self.date = date
            self.createdAt = createdAt
        }
    }

    @Model
    final class Recipe {
        var id: UUID
        var name: String
        var notes: String?
        var servingsYield: Double
        var isFavorite: Bool
        var totalCalories: Double
        var totalProtein: Double?
        var totalCarbs: Double?
        var totalFat: Double?
        @Relationship(deleteRule: .cascade, inverse: \RecipeIngredient.recipe)
        var ingredients: [RecipeIngredient] = []
        var createdAt: Date
        var lastUsedAt: Date?

        init(
            id: UUID = UUID(),
            name: String = "",
            notes: String? = nil,
            servingsYield: Double = 1,
            isFavorite: Bool = false,
            totalCalories: Double = 0,
            totalProtein: Double? = nil,
            totalCarbs: Double? = nil,
            totalFat: Double? = nil,
            createdAt: Date = Date(),
            lastUsedAt: Date? = nil
        ) {
            self.id = id
            self.name = name
            self.notes = notes
            self.servingsYield = servingsYield
            self.isFavorite = isFavorite
            self.totalCalories = totalCalories
            self.totalProtein = totalProtein
            self.totalCarbs = totalCarbs
            self.totalFat = totalFat
            self.createdAt = createdAt
            self.lastUsedAt = lastUsedAt
        }
    }

    @Model
    final class RecipeIngredient {
        var id: UUID
        var recipe: Recipe?
        var foodItem: FoodItem?
        var foodName: String
        var servings: Double
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var createdAt: Date

        init(
            id: UUID = UUID(),
            foodItem: FoodItem? = nil,
            foodName: String = "",
            servings: Double = 1.0,
            calories: Double = 0,
            protein: Double? = nil,
            carbs: Double? = nil,
            fat: Double? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.foodItem = foodItem
            self.foodName = foodName
            self.servings = servings
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.createdAt = createdAt
        }
    }
}

/// Live schema (v3.0.0) — references the current top-level model classes (adds
/// secondary-nutrient snapshots on `Recipe` and `RecipeIngredient`).
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        [
            FoodItem.self,
            LogEntry.self,
            WeightEntry.self,
            UserSettings.self,
            WeeklyCheckin.self,
            WaterEntry.self,
            Recipe.self,
            RecipeIngredient.self
        ]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self)
        ]
    }
}

// MARK: - Non-destructive persistent-store recovery

/// Owns the active SwiftData container and keeps a failed persistent store intact.
/// A tiny in-memory container lets the app present recovery UI without ever opening
/// ContentView against a corrupt/mismatched database. Destructive reset is only
/// available after an explicit, double-confirmed user action.
@MainActor
final class PersistentStoreController: ObservableObject {
    struct Failure {
        let message: String
        let backupURLs: [URL]
    }

    private static let logger = Logger(subsystem: "com.gabrielfuel.app", category: "PersistentStore")

    let schema: Schema
    let configuration: ModelConfiguration

    @Published private(set) var container: ModelContainer
    @Published private(set) var failure: Failure?
    @Published private(set) var generation = UUID()

    var isReady: Bool { failure == nil }

    func makeCurrent() { Self.current = self }

    /// The app's one store, for Siri intents that run without any UI.
    private(set) static var current: PersistentStoreController?

    init(
        resetForUITests: Bool,
        configuration injectedConfiguration: ModelConfiguration? = nil
    ) {
        let resolvedSchema = Schema(versionedSchema: SchemaV3.self)
        schema = resolvedSchema

        #if DEBUG
        // UI flows need a fresh deterministic store on every process launch.
        // An in-memory store avoids unlinking a shared App-Group SQLite file
        // while the previous Simulator process is still finishing shutdown.
        let reseedPersistentDemo = ProcessInfo.processInfo.arguments.contains("-reseedDemoData")
        let usesUITestMemoryStore = resetForUITests && !reseedPersistentDemo && injectedConfiguration == nil
        #else
        let usesUITestMemoryStore = false
        #endif

        configuration = injectedConfiguration
            ?? ModelConfiguration(schema: resolvedSchema, isStoredInMemoryOnly: usesUITestMemoryStore)

        #if DEBUG
        if (resetForUITests || reseedPersistentDemo) && !usesUITestMemoryStore {
            Self.wipeStore(at: configuration.url)
        }
        #endif

        do {
            container = try Self.makePersistentContainer(schema: schema, configuration: configuration)
        } catch {
            let backups = Self.backupStore(at: configuration.url)
            Self.logger.error("Persistent store failed to open; original kept intact: \(error.localizedDescription, privacy: .public)")
            container = Self.makeRecoveryContainer(schema: schema)
            failure = Failure(message: error.localizedDescription, backupURLs: backups)
        }
    }

    func retry() {
        do {
            let reopened = try Self.makePersistentContainer(schema: schema, configuration: configuration)
            container = reopened
            failure = nil
            generation = UUID()
            Self.logger.info("Persistent store reopened successfully")
        } catch {
            let existingBackups = failure?.backupURLs ?? []
            let backups = existingBackups.isEmpty ? Self.backupStore(at: configuration.url) : existingBackups
            failure = Failure(message: error.localizedDescription, backupURLs: backups)
            Self.logger.error("Persistent store retry failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Called only from the recovery screen after its destructive confirmation.
    /// A best-effort raw-store snapshot is taken again immediately before deletion.
    func resetStoreAfterConfirmation() {
        let finalBackup = Self.backupStore(at: configuration.url)
        let preservedBackups = finalBackup.isEmpty ? (failure?.backupURLs ?? []) : finalBackup
        Self.wipeStore(at: configuration.url)

        do {
            let fresh = try Self.makePersistentContainer(schema: schema, configuration: configuration)
            container = fresh
            failure = nil
            generation = UUID()
            Self.logger.notice("User reset the persistent store after recovery confirmation; backup count: \(preservedBackups.count)")
        } catch {
            failure = Failure(message: error.localizedDescription, backupURLs: preservedBackups)
            Self.logger.fault("Fresh persistent store failed after confirmed reset: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func makePersistentContainer(
        schema: Schema,
        configuration: ModelConfiguration
    ) throws -> ModelContainer {
        try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [configuration]
        )
    }

    private static func makeRecoveryContainer(schema: Schema) -> ModelContainer {
        let memoryConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        do {
            return try ModelContainer(
                for: schema,
                migrationPlan: AppMigrationPlan.self,
                configurations: [memoryConfiguration]
            )
        } catch {
            // An in-memory container has no disk or migration dependency. If this
            // fails, the compiled model itself is invalid and no recovery UI can run.
            fatalError("Invalid compiled SwiftData schema: \(error)")
        }
    }

    /// Copies the SQLite store plus WAL/SHM sidecars into Documents. The files
    /// remain untouched at their source and can be shared from the recovery UI.
    private static func backupStore(at storeURL: URL) -> [URL] {
        let fm = FileManager.default
        let sourceDirectory = storeURL.deletingLastPathComponent()
        let storeName = storeURL.lastPathComponent
        let sourceURLs = [storeName, storeName + "-wal", storeName + "-shm"]
            .map { sourceDirectory.appendingPathComponent($0) }
            .filter { fm.fileExists(atPath: $0.path) }
        guard !sourceURLs.isEmpty,
              let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return []
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let nonce = UUID().uuidString.prefix(8)
        let directory = documents
            .appendingPathComponent(
                "GabrielFuel-Recovery-\(formatter.string(from: Date()))-\(nonce)",
                isDirectory: true
            )

        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            logger.error("Could not create recovery directory: \(error.localizedDescription, privacy: .public)")
            return []
        }

        var copied: [URL] = []
        for source in sourceURLs {
            let destination = directory.appendingPathComponent(source.lastPathComponent)
            do {
                try fm.copyItem(at: source, to: destination)
                copied.append(destination)
            } catch {
                logger.error("Could not copy recovery file \(source.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return copied
    }

    nonisolated static func wipeStore(at storeURL: URL) {
        let fm = FileManager.default
        let directory = storeURL.deletingLastPathComponent()
        let storeName = storeURL.lastPathComponent
        for name in [storeName, storeName + "-shm", storeName + "-wal"] {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}

private struct PersistentStoreRecoveryView: View {
    @ObservedObject var controller: PersistentStoreController
    @State private var showResetConfirmation = false
    @State private var showFinalResetConfirmation = false
    @State private var showShareSheet = false

    private var failure: PersistentStoreController.Failure? { controller.failure }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.bgPrimary, Color.bgSecondary],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LetterTile(systemImage: "externaldrive.badge.exclamationmark", tint: .warningRed, size: 72)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("DATEN SIND GESCHÜTZT")
                            .font(.appPill)
                            .tracking(1.5)
                            .foregroundStyle(Color.seaGlass)
                        Text("Datenbank konnte nicht geöffnet werden")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                        Text("GabrielFuel hat nichts gelöscht. Versuche es erneut oder teile zuerst die automatisch erstellte Sicherung.")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let failure {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(
                                failure.backupURLs.isEmpty
                                    ? "Keine Store-Datei zum Sichern gefunden"
                                    : "Sicherheitskopie mit \(failure.backupURLs.count) Datei(en) erstellt",
                                systemImage: failure.backupURLs.isEmpty ? "info.circle" : "checkmark.shield.fill"
                            )
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(failure.backupURLs.isEmpty ? Color.textSecondary : Color.seaGlass)

                            Text(failure.message)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                                .lineLimit(4)
                        }
                        .padding(14)
                        .premiumCard()
                    }

                    VStack(spacing: 10) {
                        Button("Erneut versuchen") { controller.retry() }
                            .primaryCTAStyle()

                        if failure?.backupURLs.isEmpty == false {
                            Button {
                                showShareSheet = true
                            } label: {
                                Label("Sicherheitskopie teilen", systemImage: "square.and.arrow.up")
                                    .font(.appHeadline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .foregroundStyle(Color.textPrimary)
                                    .background(Color.bgSecondary)
                                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous))
                            }
                            .buttonStyle(PremiumPressStyle())
                        }

                        Button(role: .destructive) {
                            showResetConfirmation = true
                        } label: {
                            Text("Mit leerer Datenbank starten")
                                .font(.appCaption.weight(.semibold))
                                .foregroundStyle(Color.warningRed)
                                .padding(.vertical, 10)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 54)
                .padding(.bottom, 32)
            }
        }
        .sheet(isPresented: $showShareSheet) {
            ActivityShareSheet(items: failure?.backupURLs ?? [])
        }
        .confirmationDialog(
            "Lokale Daten zurücksetzen?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Weiter", role: .destructive) { showFinalResetConfirmation = true }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Nutze diese Option nur, wenn ‚Erneut versuchen‘ nicht funktioniert. Die bestehende Datenbank bleibt in der Sicherung erhalten.")
        }
        .confirmationDialog(
            "Wirklich leer neu starten?",
            isPresented: $showFinalResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Datenbank sichern und zurücksetzen", role: .destructive) {
                controller.resetStoreAfterConfirmation()
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// App-wide light/dark choice (Einstellungen → Darstellung). Stored per device in
/// UserDefaults and applied via `window.overrideUserInterfaceStyle`, which (unlike
/// `preferredColorScheme`) also reaches sheets/alerts and switches back to
/// "Wie System" without a relaunch.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appAppearance"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light:  return "Hell"
        case .dark:   return "Dunkel"
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    @MainActor
    static func apply(_ raw: String) {
        let style = (AppAppearance(rawValue: raw) ?? .system).interfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

@main
struct GabrielFuelApp: App {
    @AppStorage(AppAppearance.storageKey) private var appearanceRaw: String = AppAppearance.system.rawValue
    @StateObject private var storeController: PersistentStoreController
    @StateObject private var networkMonitor = NetworkMonitor()
    @StateObject private var healthKitService = HealthKitService()
    @StateObject private var workoutService = WorkoutService()
    /// Strong reference — UNUserNotificationCenter.delegate is weak.
    private let notificationResponder = NotificationResponder()

    private var forceOnboardingForUITests: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-uiTestFreshInstall")
        #else
        false
        #endif
    }

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let shouldResetForUITests: Bool

        #if DEBUG
        // Unit tests run inside this app; days marked incomplete on the simulator
        // would otherwise leak into the algorithm tests' expected day counts.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            UserDefaults.standard.removeObject(forKey: IncompleteDays.storageKey)
        }
        shouldResetForUITests = arguments.contains("-uiTestReset")
            || arguments.contains("-uiTestFreshInstall")
            || arguments.contains("-uiTestTargetReached")
            || arguments.contains("-reseedDemoData")
        if shouldResetForUITests {
            // SwiftData reset alone is not a deterministic UI-test reset: small
            // presentation preferences live in UserDefaults. A dismissed recipe
            // combo otherwise remains hidden in later test runs even though its
            // underlying meals were freshly seeded.
            for key in [
                "dismissedRecipeCombos",
                "hasSeenFirstUseHint",
                IncompleteDays.storageKey,
                "statsRange_kalorien",
                "statsRange_gewicht",
                "statsRange_makros",
                "statsRange_lebensmittel",
                "statsRange_adherence",
                "statsRange_adaptive",
            ] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        #else
        shouldResetForUITests = false
        #endif

        let controller = PersistentStoreController(resetForUITests: shouldResetForUITests)
        _storeController = StateObject(wrappedValue: controller)
        controller.makeCurrent()

        #if DEBUG
        // Populate the store with a realistic snapshot on first launch so the UI can be
        // reviewed without manual entry. `-uiTestFreshInstall` intentionally skips it
        // so onboarding and empty-state tests exercise the real Release experience.
        if controller.isReady && !arguments.contains("-uiTestFreshInstall") {
            DummyDataSeeder.seedIfEmpty(context: controller.container.mainContext)
            if arguments.contains("-uiTestTargetReached") {
                // Deterministic, Debug-only visual/regression state for the
                // achieved-goal transition. Never ships into Release behavior.
                let context = controller.container.mainContext
                if let settings = (try? context.fetch(FetchDescriptor<UserSettings>()))?.first,
                   let latest = (try? context.fetch(FetchDescriptor<WeightEntry>()))?
                    .max(by: { $0.date < $1.date }) {
                    settings.adaptiveModeEnabled = true
                    settings.goalMode = .cut
                    settings.weeklyRateKg = -0.5
                    settings.targetWeightKg = latest.weight
                    try? context.save()
                }
            }
        }
        #endif

        // Reminder tap / "Jetzt loggen" action → add sheet.
        UNUserNotificationCenter.current().delegate = notificationResponder
        NotificationScheduler.registerCategories()

        // Register on every launch, including HealthKit background launches.
        if controller.isReady,
           let settings = (try? controller.container.mainContext.fetch(FetchDescriptor<UserSettings>()))?.first,
           settings.healthKitSyncEnabled {
            StepWidgetSync.shared.start()
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if storeController.isReady {
                    ContentView(
                        forceOnboardingForUITests: forceOnboardingForUITests
                    )
                        .id(storeController.generation)
                } else {
                    PersistentStoreRecoveryView(controller: storeController)
                }
            }
            .environmentObject(networkMonitor)
            .environmentObject(healthKitService)
            .environmentObject(workoutService)
            .onAppear { AppAppearance.apply(appearanceRaw) }
            .onChange(of: appearanceRaw) { _, new in AppAppearance.apply(new) }
            .task(id: storeController.generation) {
                    guard storeController.isReady else { return }
                    // Warm the generic-food catalog off the main thread so the 1.3 MB
                    // JSON decode + normalized-key build is done before AddFoodSheet first
                    // opens (the lazy `shared` access would otherwise jank the main thread).
                    Task.detached(priority: .utility) { _ = GenericFoodCatalog.shared }
                    FoodDatabaseViewModel.upgradePlaceholderServings(context: storeController.container.mainContext)
                    // Re-sync local notifications on app launch from current UserSettings.
                    let context = storeController.container.mainContext
                    let descriptor = FetchDescriptor<UserSettings>()
                    if let settings = (try? context.fetch(descriptor))?.first {
                        await NotificationScheduler.applyCurrentSettings(
                            wantsLoggingReminder: settings.wantsLoggingReminder,
                            loggingHour: settings.loggingReminderHour,
                            wantsCheckinReminder: settings.wantsCheckinReminder,
                            adaptiveModeEnabled: settings.adaptiveModeEnabled
                        )
                    }
            }
        }
        .modelContainer(storeController.container)
    }
}
