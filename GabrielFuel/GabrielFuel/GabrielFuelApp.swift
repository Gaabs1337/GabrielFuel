import SwiftUI
import SwiftData
import UserNotifications

// MARK: - Versioned schema & migration plan
//
// SwiftData migrations are explicit and versioned (audit fix I-7, resolved 2026-06-01).
//
// `SchemaV1` is the FROZEN launch baseline: each nested `@Model` class is an immutable
// snapshot of the v1 shape. Never edit these — they exist so `AppMigrationPlan` can describe
// the on-disk v1 store independently of the live model classes. SwiftData derives the entity
// name from the *simple* class name, so `SchemaV1.FoodItem` persists as entity "FoodItem",
// matching both the live `FoodItem` and any v1 store on disk.
//
// `SchemaV2` references the LIVE top-level model types, so it always tracks the current shape.
// Today V1 and V2 are shape-identical (the V1→V2 stage is a no-op), but the instant a live
// model gains or loses an optional property, the V1→V2 diff becomes a real lightweight
// migration with no new plumbing. Renames and type changes do NOT qualify as lightweight —
// see step 4 below.
//
// To evolve the schema (e.g. add a property to UserSettings), follow the same V1→V2 pattern:
//   1. Freeze the OUTGOING shape: convert the current latest enum (`SchemaV2`) from
//      live-referencing into a frozen snapshot by giving it nested `@Model` copies of the
//      live classes exactly as they are now — mirroring how `SchemaV1` is written today.
//   2. Add a NEW live-referencing `enum SchemaV3: VersionedSchema` at version (3,0,0),
//      mirroring how `SchemaV2` references the top-level types today.
//   3. Edit the live model class (the actual property add) — the live shape now diverges
//      from the frozen `SchemaV2`.
//   4. Append a stage to `AppMigrationPlan.stages` between SchemaV2 and SchemaV3.
//      Use `.lightweight(fromVersion:toVersion:)` ONLY when the diff is purely additive
//      optionals, additive properties with defaults, or pure column drops. For property
//      RENAMES, TYPE CHANGES, or value transforms, use `.custom(fromVersion:toVersion:
//      willMigrate:didMigrate:)` with an explicit migration handler — a `.lightweight`
//      stage will silently null the old column on a rename.
//   5. Point `Schema(versionedSchema:)` in `init` (this file) at the new latest schema
//      (`SchemaV3`). Update the THREE test sites that also pin a schema version:
//      `AuditRegressionTests.swift` lines ~220, ~296, ~395 — otherwise the recovery
//      and migration tests stop covering the shipping schema.
// The wipe+retry fallback in `GabrielFuelApp.init` is the last-resort safety net for truly
// corrupt stores; treat any throw from a registered migration stage as a real bug and fix
// the stage, since the fallback silently deletes the user's data.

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

/// Live schema — references the current top-level model classes, so it always tracks the
/// in-code shape. This is the launch shape today (V1≡V2); future edits land here via a new
/// version + stage (see file header).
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
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
        ]
    }
}

@main
struct GabrielFuelApp: App {
    let container: ModelContainer
    @StateObject private var networkMonitor = NetworkMonitor()
    @StateObject private var healthKitService = HealthKitService()
    @StateObject private var workoutService = WorkoutService()
    /// Strong reference — UNUserNotificationCenter.delegate is weak.
    private let notificationResponder = NotificationResponder()

    init() {
        let schema = Schema(versionedSchema: SchemaV2.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        #if DEBUG
        // UI-test determinism: `-uiTestReset` wipes the store before the container
        // opens, so the DummyDataSeeder below re-seeds a fresh snapshot anchored to
        // today. DEBUG-only; never present in Release/TestFlight binaries.
        if ProcessInfo.processInfo.arguments.contains("-uiTestReset") {
            Self.wipeStore(at: config.url)
        }
        #endif

        do {
            container = try ModelContainer(
                for: schema,
                migrationPlan: AppMigrationPlan.self,
                configurations: [config]
            )
        } catch {
            // Pre-v1 dev databases may still exist on simulators / TestFlight builds without
            // a registered migration. Wipe + retry stays as last-resort fallback. Now that
            // SchemaV2 and an explicit migration plan are in place, this branch should only
            // fire for truly corrupt stores (migrations handle ordinary shape changes).
            print("ModelContainer init failed (\(error)) — wiping store and retrying.")
            Self.wipeStore(at: config.url)
            do {
                container = try ModelContainer(
                    for: schema,
                    migrationPlan: AppMigrationPlan.self,
                    configurations: [config]
                )
            } catch {
                fatalError("Failed to initialize ModelContainer even after store wipe: \(error)")
            }
        }

        #if DEBUG
        // Populate the store with a realistic snapshot on first launch so the UI can be
        // reviewed without manual entry. No-op once any LogEntry exists.
        DummyDataSeeder.seedIfEmpty(context: container.mainContext)
        #endif

        // Reminder tap / "Jetzt loggen" action → add sheet.
        UNUserNotificationCenter.current().delegate = notificationResponder
        NotificationScheduler.registerCategories()
    }

    /// Deletes the SwiftData store and its `-shm`/`-wal` sidecars at the URL SwiftData actually
    /// opened. Must use `ModelConfiguration.url` rather than a hand-computed Application Support
    /// path: the app-group entitlement makes the default store resolve into the App Group
    /// container, so wiping the sandbox path would leave the live (corrupt) store untouched and
    /// turn the wipe+retry fallback into an unrecoverable launch crash.
    static func wipeStore(at storeURL: URL) {
        let fm = FileManager.default
        let directory = storeURL.deletingLastPathComponent()
        let storeName = storeURL.lastPathComponent
        for name in [storeName, storeName + "-shm", storeName + "-wal"] {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(networkMonitor)
                .environmentObject(healthKitService)
                .environmentObject(workoutService)
                .task {
                    // Warm the generic-food catalog off the main thread so the 1.3 MB
                    // JSON decode + normalized-key build is done before AddFoodSheet first
                    // opens (the lazy `shared` access would otherwise jank the main thread).
                    Task.detached(priority: .utility) { _ = GenericFoodCatalog.shared }
                    // Re-sync local notifications on app launch from current UserSettings.
                    let context = container.mainContext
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
        .modelContainer(container)
    }
}
