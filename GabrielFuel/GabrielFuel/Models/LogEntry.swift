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

/// A validated, non-persisted log payload. The add-food sheet can stage several
/// of these before writing anything, which keeps multi-add cancellable and avoids
/// pretending already-persisted entries are a shopping cart.
struct FoodLogDraft: Identifiable {
    let id: UUID
    let foodItem: FoodItem?
    let catalogFood: GenericFood?
    let offProduct: OFFProduct?
    let recipe: Recipe?
    let foodName: String
    let servings: Double
    let servingLabel: String?
    let calories: Double
    let protein: Double?
    let carbs: Double?
    let fat: Double?
    let sugar: Double?
    let fiber: Double?
    let salt: Double?
    let mealType: MealType
    let date: Date

    init(
        id: UUID = UUID(),
        foodItem: FoodItem? = nil,
        catalogFood: GenericFood? = nil,
        offProduct: OFFProduct? = nil,
        recipe: Recipe? = nil,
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
        date: Date
    ) {
        self.id = id
        self.foodItem = foodItem
        self.catalogFood = catalogFood
        self.offProduct = offProduct
        self.recipe = recipe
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
    }

    init(repeating entry: LogEntry, mealType: MealType, date: Date) {
        self.init(
            foodItem: entry.foodItem,
            foodName: entry.foodName,
            servings: entry.servings,
            servingLabel: entry.servingLabel,
            calories: entry.calories,
            protein: entry.protein,
            carbs: entry.carbs,
            fat: entry.fat,
            sugar: entry.sugar,
            fiber: entry.fiber,
            salt: entry.salt,
            mealType: mealType,
            date: date
        )
    }

    var isValid: Bool {
        let values = [calories, protein, carbs, fat, sugar, fiber, salt].compactMap { $0 }
        return !foodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && servings.isFinite && servings > 0
            && values.allSatisfy { $0.isFinite && $0 >= 0 }
    }

    /// A live food may occur only once per target meal in the staging tray. A
    /// second choice replaces its amount. Snapshot-only Quick-Adds remain distinct.
    var stagingKey: String {
        if let foodItem {
            return "\(mealType.rawValue)|food:\(foodItem.id.uuidString)"
        }
        if let catalogFood { return "\(mealType.rawValue)|catalog:\(catalogFood.id)" }
        if let offProduct { return "\(mealType.rawValue)|off:\(offProduct.offId ?? offProduct.barcode ?? offProduct.displayName)" }
        return "\(mealType.rawValue)|draft:\(id.uuidString)"
    }

    func retargeted(to mealType: MealType) -> FoodLogDraft {
        FoodLogDraft(
            id: id, foodItem: foodItem, catalogFood: catalogFood, offProduct: offProduct,
            recipe: recipe, foodName: foodName,
            servings: servings, servingLabel: servingLabel,
            calories: calories, protein: protein, carbs: carbs, fat: fat,
            sugar: sugar, fiber: fiber, salt: salt,
            mealType: mealType, date: date
        )
    }

    func reidentified(as id: UUID) -> FoodLogDraft {
        FoodLogDraft(
            id: id, foodItem: foodItem, catalogFood: catalogFood, offProduct: offProduct,
            recipe: recipe, foodName: foodName,
            servings: servings, servingLabel: servingLabel,
            calories: calories, protein: protein, carbs: carbs, fat: fat,
            sugar: sugar, fiber: fiber, salt: salt,
            mealType: mealType, date: date
        )
    }
}

/// Single entry point for creating a food log entry and mirroring it to HealthKit.
/// The add / quick-add / recipe flows each inline this create-insert-mirror
/// sequence; the convenience features (duplicate, 1-tap log, copy-day) route
/// through here so logging stays consistent and the HK mirror can't drift.
@MainActor
enum FoodLogger {
    /// The latest Health write. Background intents wait for it before they return.
    private(set) static var healthMirror: Task<Void, Never>?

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
        settings: UserSettings?,
        healthKitDelay: Duration? = nil
    ) -> LogEntry? {
        let draft = FoodLogDraft(
            foodItem: foodItem, foodName: foodName, servings: servings,
            servingLabel: servingLabel, calories: calories, protein: protein,
            carbs: carbs, fat: fat, sugar: sugar, fiber: fiber, salt: salt,
            mealType: mealType, date: date
        )
        return logBatch([draft], context: context, healthKit: healthKit, settings: settings,
                        healthKitDelay: healthKitDelay).first
    }

    /// Writes a staged selection as one local transaction: one save and one widget
    /// refresh. HealthKit still receives one tagged sample set per LogEntry, but the
    /// sync state is only advanced when every mirror succeeds.
    @discardableResult
    static func logBatch(
        _ drafts: [FoodLogDraft],
        context: ModelContext,
        healthKit: HealthKitService,
        settings: UserSettings?,
        healthKitDelay: Duration? = nil
    ) -> [LogEntry] {
        guard !drafts.isEmpty, drafts.allSatisfy(\.isValid) else { return [] }
        return persist(drafts, context: context, healthKit: healthKit, settings: settings,
                       healthKitDelay: healthKitDelay)
    }

    private static func persist(
        _ drafts: [FoodLogDraft],
        context: ModelContext,
        healthKit: HealthKitService,
        settings: UserSettings?,
        healthKitDelay: Duration?
    ) -> [LogEntry] {
        let now = Date()
        let database = FoodDatabaseViewModel()
        let entries = drafts.map { draft in
            let foodItem: FoodItem?
            if let catalogFood = draft.catalogFood {
                foodItem = database.createFoodItem(from: catalogFood, context: context)
            } else if let offProduct = draft.offProduct {
                foodItem = database.createFoodItem(from: offProduct, context: context)
            } else {
                foodItem = draft.foodItem
            }
            let entry = LogEntry(
                foodItem: foodItem,
                foodName: draft.foodName,
                servings: draft.servings,
                servingLabel: draft.servingLabel,
                calories: draft.calories,
                protein: draft.protein,
                carbs: draft.carbs,
                fat: draft.fat,
                sugar: draft.sugar,
                fiber: draft.fiber,
                salt: draft.salt,
                mealType: draft.mealType,
                date: draft.date
            )
            foodItem?.updatedAt = now
            draft.recipe?.lastUsedAt = now
            context.insert(entry)
            return entry
        }

        // Persist before mirroring so Health never contains samples for a local
        // batch that failed to reach disk.
        do {
            try context.save()
        } catch {
            context.rollback()
            return []
        }
        WidgetSnapshotWriter.refreshToday(context: context, settings: settings)

        // A real meal logged for today ends a running fast (black coffee doesn't).
        let todayKcal = drafts
            .filter { Calendar.current.isDateInToday($0.date) }
            .reduce(0) { $0 + $1.calories }
        if todayKcal > 0 {
            FastingStore.shared.noteMealLogged(kcal: todayKcal, loggedFor: Date())
        }

        if settings?.healthKitSyncEnabled == true {
            let entryIds = entries.map(\.id)
            healthMirror = Task {
                if let healthKitDelay {
                    try? await Task.sleep(for: healthKitDelay)
                }
                var allSucceeded = true
                var mirroredAny = false
                for entryId in entryIds {
                    // Re-fetch live entry after delay: if undone, skip; if edited
                    // during the delay, mirror the latest values after clearing any
                    // prior samples so HealthKit never double-counts stale values.
                    var descriptor = FetchDescriptor<LogEntry>(
                        predicate: #Predicate { $0.id == entryId }
                    )
                    descriptor.fetchLimit = 1
                    guard let live = (try? context.fetch(descriptor))?.first else { continue }
                    let calories = live.calories
                    let protein = live.protein
                    let carbs = live.carbs
                    let fat = live.fat
                    let sampleDate = HealthKitService.sampleDate(forDay: live.date, loggedAt: live.createdAt)
                    if healthKitDelay != nil {
                        await healthKit.deleteLogEntrySamples(externalId: entryId)
                    }
                    let ok = await healthKit.mirrorDietary(
                        calories: calories,
                        protein: protein,
                        carbs: carbs,
                        fat: fat,
                        date: sampleDate,
                        externalId: entryId
                    )
                    // Undo can delete the local entry while HealthKit is saving.
                    // A post-write check closes that race: the undo-side delete
                    // may have run before these samples became visible in Health.
                    guard (try? context.fetch(descriptor))?.isEmpty == false else {
                        await healthKit.deleteLogEntrySamples(externalId: entryId)
                        continue
                    }
                    mirroredAny = true
                    allSucceeded = allSucceeded && ok
                }
                if mirroredAny && allSucceeded {
                    settings?.healthKitLastSync = Date()
                }
            }
        }
        return entries
    }

    /// Removes exactly the entries created by an undoable convenience action and
    /// their HealthKit samples. Deletion is unconditional with respect to the
    /// current sync toggle because the samples may have been written while sync was on.
    @discardableResult
    static func delete(
        _ entries: [LogEntry],
        context: ModelContext,
        healthKit: HealthKitService,
        settings: UserSettings?
    ) -> Bool {
        let ids = entries.map(\.id)
        entries.forEach(context.delete)
        do {
            try context.save()
        } catch {
            context.rollback()
            return false
        }
        WidgetSnapshotWriter.refreshToday(context: context, settings: settings)
        Task {
            for id in ids {
                await healthKit.deleteLogEntrySamples(externalId: id)
            }
        }
        return true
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

    /// Portion-memory lookup scoped to a meal. An exact-slot match wins; when the
    /// user has never logged this food in that slot, the global latest entry keeps
    /// the existing helpful fallback before the FoodItem default is used.
    static func mostRecentEntry(
        for item: FoodItem,
        mealType: MealType,
        in context: ModelContext
    ) -> LogEntry? {
        let itemId = item.id
        let descriptor = FetchDescriptor<LogEntry>(
            predicate: #Predicate { $0.foodItem?.id == itemId },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let entries = (try? context.fetch(descriptor)) ?? []
        return entries.first(where: { $0.mealType == mealType }) ?? entries.first
    }

    /// Repeats the exact stored snapshot into another day / meal slot. Nutrients
    /// deliberately come from the LogEntry rather than today's FoodItem values:
    /// "repeat" should reproduce what the user sees in history, even after a food
    /// was edited or deleted.
    @discardableResult
    static func repeatLog(
        _ source: LogEntry,
        mealType: MealType,
        date: Date,
        context: ModelContext,
        healthKit: HealthKitService,
        settings: UserSettings?
    ) -> LogEntry? {
        log(
            foodItem: source.foodItem,
            foodName: source.foodName,
            servings: source.servings,
            servingLabel: source.servingLabel,
            calories: source.calories,
            protein: source.protein,
            carbs: source.carbs,
            fat: source.fat,
            sugar: source.sugar,
            fiber: source.fiber,
            salt: source.salt,
            mealType: mealType,
            date: date,
            context: context,
            healthKit: healthKit,
            settings: settings
        )
    }
}
