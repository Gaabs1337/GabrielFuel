import Foundation
import SwiftData

/// The four fixed meal slots shown on the home screen.
/// PERSISTED rawValue contract: do NOT change the German strings without a `.custom` migration
/// stage — every existing `LogEntry.mealType` row on disk decodes through this enum.
/// Locked by `PersistedSchemaStabilityTests.test_MealType_rawValues_locked`.
enum MealType: String, Codable, CaseIterable {
    case breakfast = "Frühstück"
    case lunch = "Mittagessen"
    case dinner = "Abendessen"
    case snack = "Snacks"

    var icon: String {
        switch self {
        case .breakfast: return "sunrise.fill"
        case .lunch: return "sun.max.fill"
        case .dinner: return "moon.fill"
        case .snack: return "apple.logo"
        }
    }
}

/// A single food log entry tied to a meal slot and a calendar day.
/// `foodName` is always a snapshot copy of the product name so deleting the `FoodItem`
/// does not corrupt historical data. `date` is always normalised to start-of-day.
@Model
class LogEntry {
    var id: UUID
    /// Weak reference — may be nil if the food item was deleted (Quick-Add entries start nil).
    var foodItem: FoodItem?
    /// Snapshot of the product name at log time, used for display even if foodItem is deleted.
    var foodName: String
    var servings: Double
    /// Pre-computed kcal total (caloriesPerServing × servings) stored for fast aggregation.
    var calories: Double
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    // Secondary nutrients (optional additions — lightweight-migration safe).
    var sugar: Double?
    var fiber: Double?
    var salt: Double?
    var mealType: MealType
    /// Unit name chosen at log time ("Stück", "Portion", "g"). nil ⇒ legacy/"Portion".
    var servingLabel: String?
    /// Normalised to Calendar.startOfDay for straightforward date-range queries.
    var date: Date
    var createdAt: Date

    init(
        id: UUID = UUID(),
        foodItem: FoodItem? = nil,
        foodName: String,
        servings: Double = 1.0,
        servingLabel: String? = nil,
        calories: Double,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil,
        sugar: Double? = nil,
        fiber: Double? = nil,
        salt: Double? = nil,
        mealType: MealType,
        date: Date = Date()
    ) {
        self.id = id
        self.foodItem = foodItem
        self.foodName = foodName
        self.servings = servings
        self.servingLabel = servingLabel
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.sugar = sugar
        self.fiber = fiber
        self.salt = salt
        self.mealType = mealType
        self.date = Calendar.current.startOfDay(for: date)
        self.createdAt = Date()
    }
}

/// Single entry point for creating a food log entry and mirroring it to HealthKit.
/// The add / quick-add / recipe flows each inline this create-insert-mirror
/// sequence; the convenience features (duplicate, 1-tap log, copy-day) route
/// through here so logging stays consistent and the HK mirror can't drift.
@MainActor
enum FoodLogger {
    /// Builds a `LogEntry`, inserts it, and (when sync is on) writes the matching
    /// HealthKit samples tagged with the entry's id. Returns the created entry.
    @discardableResult
    static func log(
        foodItem: FoodItem? = nil,
        foodName: String,
        servings: Double,
        servingLabel: String?,
        calories: Double,
        protein: Double?,
        carbs: Double?,
        fat: Double?,
        sugar: Double? = nil,
        fiber: Double? = nil,
        salt: Double? = nil,
        mealType: MealType,
        date: Date,
        context: ModelContext,
        healthKit: HealthKitService,
        settings: UserSettings?
    ) -> LogEntry {
        let entry = LogEntry(
            foodItem: foodItem,
            foodName: foodName,
            servings: servings,
            servingLabel: servingLabel,
            calories: calories,
            protein: protein,
            carbs: carbs,
            fat: fat,
            sugar: sugar,
            fiber: fiber,
            salt: salt,
            mealType: mealType,
            date: date
        )
        foodItem?.updatedAt = Date()
        context.insert(entry)
        // Persist before mirroring: the HK write below fires immediately, while
        // autosave-only persistence left a window where Health had samples for an
        // entry that never reached disk (crash / background kill).
        try? context.save()

        // Publish the widget snapshot from the log path itself: HomeView's
        // onChange observers only run while Home is mounted, so logging via the
        // global "+" FAB on another tab (or the widget deep link) left the
        // home-screen widget stale until the next Home visit.
        WidgetSnapshotWriter.refreshToday(context: context, settings: settings)

        if settings?.healthKitSyncEnabled == true {
            let id = entry.id
            let sampleDate = HealthKitService.sampleDate(forDay: entry.date, loggedAt: entry.createdAt)
            Task {
                let ok = await healthKit.mirrorDietary(
                    calories: calories, protein: protein, carbs: carbs, fat: fat,
                    date: sampleDate, externalId: id
                )
                if ok {
                    await MainActor.run { settings?.healthKitLastSync = Date() }
                }
            }
        }
        return entry
    }

    /// The most recent prior log for `item`, used to seed quick-log + the portion
    /// picker at the quantity/unit the user last chose for this food. Sorted by
    /// `createdAt` descending, limited to one row.
    static func mostRecentEntry(for item: FoodItem, in context: ModelContext) -> LogEntry? {
        let itemId = item.id
        var descriptor = FetchDescriptor<LogEntry>(
            predicate: #Predicate { $0.foodItem?.id == itemId },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }
}
