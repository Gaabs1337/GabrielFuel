import Foundation
import SwiftData

/// Where the food item originated — affects how it is displayed and whether it can be synced back.
/// PERSISTED rawValue contract: do NOT change the strings without a `.custom` migration stage —
/// every existing `FoodItem.source` row on disk decodes through this enum.
/// Locked by `PersistedSchemaStabilityTests.test_FoodSource_rawValues_locked`.
enum FoodSource: String, Codable {
    case manual = "manual"
    case openFoodFacts = "openfoodfacts"
    /// Bundled BLS generic-food catalog. Additive — no existing row decodes to it.
    case generic = "generic"
}

/// Persistent food item stored in the local SwiftData database.
/// Stores a canonical per-100 (g/ml) nutrition base + a list of named serving
/// options. Per-serving values are exposed as read-only computed accessors derived
/// from the per-100 base × the default serving, so existing read sites keep working.
@Model
class FoodItem {
    var id: UUID
    var name: String

    // Canonical per-100 nutrition base.
    var caloriesPer100: Double
    var proteinPer100: Double?
    var carbsPer100: Double?
    var fatPer100: Double?
    // Secondary nutrients per 100 (optional additions — lightweight-migration safe,
    // see the schema convention in GabrielFuelApp.swift: new properties must be
    // optional or defaulted).
    var sugarPer100: Double?
    var fiberPer100: Double?
    var saltPer100: Double?
    /// "g" or "ml" — physical unit of the per-100 base and all gramEquivalents.
    var baseUnit: String

    /// Named serving units. ALWAYS includes the base unit first (name == baseUnit, gramEquivalent == 1).
    var servingOptions: [ServingOption]
    /// Index into `servingOptions` pre-selected when the picker opens.
    var defaultServingIndex: Int

    var isFavorite: Bool
    /// EAN-8, EAN-13 or UPC barcode if sourced via scanner.
    var barcode: String?
    /// OpenFoodFacts product `_id` for deduplication on re-import.
    var openFoodFactsId: String?
    /// Bundled-catalog id (BLS SBLS code) for dedup on re-log. Optional → lightweight-migration safe.
    var catalogId: String?
    /// Front thumbnail URL from OpenFoodFacts (optional display).
    var imageURL: String?
    var source: FoodSource
    var createdAt: Date
    /// Updated on every edit and on each log — used to rank "recently used" items.
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        caloriesPer100: Double,
        baseUnit: String = "g",
        proteinPer100: Double? = nil,
        carbsPer100: Double? = nil,
        fatPer100: Double? = nil,
        sugarPer100: Double? = nil,
        fiberPer100: Double? = nil,
        saltPer100: Double? = nil,
        servingOptions: [ServingOption]? = nil,
        defaultServingIndex: Int = 0,
        isFavorite: Bool = false,
        barcode: String? = nil,
        openFoodFactsId: String? = nil,
        catalogId: String? = nil,
        imageURL: String? = nil,
        source: FoodSource = .manual
    ) {
        self.id = id
        self.name = name
        self.caloriesPer100 = caloriesPer100
        self.baseUnit = baseUnit
        self.proteinPer100 = proteinPer100
        self.carbsPer100 = carbsPer100
        self.fatPer100 = fatPer100
        self.sugarPer100 = sugarPer100
        self.fiberPer100 = fiberPer100
        self.saltPer100 = saltPer100
        // Guarantee the base unit is always present as the first option.
        let base = ServingOption(name: baseUnit, gramEquivalent: 1)
        var opts = servingOptions ?? []
        // Drop any pre-existing base-unit entry so we never duplicate it, even if
        // a caller passed it at an index other than 0.
        opts.removeAll { $0.name == baseUnit && $0.gramEquivalent == 1 }
        opts.insert(base, at: 0)
        self.servingOptions = opts
        self.defaultServingIndex = min(max(defaultServingIndex, 0), opts.count - 1)
        self.isFavorite = isFavorite
        self.barcode = barcode
        self.openFoodFactsId = openFoodFactsId
        self.catalogId = catalogId
        self.imageURL = imageURL
        self.source = source
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    // MARK: - Derived convenience (read-only). Single source of truth is the per-100 base.
    // These keep existing call sites (NutritionCalculator, RecipeBuilderView, AddFoodSheet
    // display, DummyDataSeeder logging) working without change. Computed → not persisted.

    /// The serving used as reference for the per-serving accessors below (bounds-safe).
    var defaultServing: ServingOption {
        guard !servingOptions.isEmpty else { return ServingOption(name: baseUnit, gramEquivalent: 1) }
        let idx = min(max(defaultServingIndex, 0), servingOptions.count - 1)
        return servingOptions[idx]
    }
    var servingSize: Double { defaultServing.gramEquivalent }
    var servingUnit: String { defaultServing.name }
    var caloriesPerServing: Double { caloriesPer100 / 100 * servingSize }

    /// Subtitle for compact food rows (search / recents).
    /// - Named default serving → "106 kcal · 1 Stück (120 g)". The old
    ///   "<grams><name>" concatenation rendered "120Stück" — no space, and it
    ///   read as "120 pieces" when it meant "one 120-g piece".
    /// - Base-unit default serving (gramEquivalent 1) → per-serving would be a
    ///   meaningless per-1g value ("8 kcal · 1 g"); use the per-100 basis:
    ///   "884 kcal · 100 ml".
    var compactRowSubtitle: String {
        if defaultServing.name == baseUnit && defaultServing.gramEquivalent == 1 {
            return "\(Int(caloriesPer100.rounded()).formatted()) kcal · 100 \(baseUnit)"
        }
        return "\(Int(caloriesPerServing.rounded()).formatted()) kcal · 1 \(servingUnit) (\(Int(servingSize)) \(baseUnit))"
    }
    var proteinPerServing: Double? { proteinPer100.map { $0 / 100 * servingSize } }
    var carbsPerServing: Double? { carbsPer100.map { $0 / 100 * servingSize } }
    var fatPerServing: Double? { fatPer100.map { $0 / 100 * servingSize } }

    /// Totals for an absolute gram/ml amount of this food.
    func totals(grams: Double) -> (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        (
            kcal:    caloriesPer100 / 100 * grams,
            protein: proteinPer100.map { $0 / 100 * grams },
            carbs:   carbsPer100.map   { $0 / 100 * grams },
            fat:     fatPer100.map     { $0 / 100 * grams }
        )
    }

    /// Secondary-nutrient totals for an absolute gram/ml amount.
    func micros(grams: Double) -> (sugar: Double?, fiber: Double?, salt: Double?) {
        (
            sugar: sugarPer100.map { $0 / 100 * grams },
            fiber: fiberPer100.map { $0 / 100 * grams },
            salt:  saltPer100.map  { $0 / 100 * grams }
        )
    }
}
