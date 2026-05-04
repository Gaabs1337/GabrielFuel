import Foundation
import SwiftData

/// Where the food item originated — affects how it is displayed and whether it can be synced back.
enum FoodSource: String, Codable {
    case manual = "manual"
    case openFoodFacts = "openfoodfacts"
}

/// Persistent food item stored in the local SwiftData database.
/// All macro values are per-serving (not per 100g), so they can be multiplied directly by `servings` at log time.
@Model
class FoodItem {
    var id: UUID
    var name: String
    /// Kilocalories for one serving of `servingSize` `servingUnit`.
    var caloriesPerServing: Double
    /// Numeric portion size, e.g. 100 (for "100g") or 1 (for "1 Stück").
    var servingSize: Double
    /// Unit string shown to the user, e.g. "g", "ml", "Stück".
    var servingUnit: String
    var proteinPerServing: Double?
    var carbsPerServing: Double?
    var fatPerServing: Double?
    var isFavorite: Bool
    /// EAN-8, EAN-13 or UPC barcode if sourced via scanner.
    var barcode: String?
    /// OpenFoodFacts product `_id` for deduplication on re-import.
    var openFoodFactsId: String?
    /// Front thumbnail URL from OpenFoodFacts (optional display).
    var imageURL: String?
    var source: FoodSource
    var createdAt: Date
    /// Updated on every edit and on each log — used to rank "recently used" items.
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        caloriesPerServing: Double,
        servingSize: Double = 100,
        servingUnit: String = "g",
        proteinPerServing: Double? = nil,
        carbsPerServing: Double? = nil,
        fatPerServing: Double? = nil,
        isFavorite: Bool = false,
        barcode: String? = nil,
        openFoodFactsId: String? = nil,
        imageURL: String? = nil,
        source: FoodSource = .manual
    ) {
        self.id = id
        self.name = name
        self.caloriesPerServing = caloriesPerServing
        self.servingSize = servingSize
        self.servingUnit = servingUnit
        self.proteinPerServing = proteinPerServing
        self.carbsPerServing = carbsPerServing
        self.fatPerServing = fatPerServing
        self.isFavorite = isFavorite
        self.barcode = barcode
        self.openFoodFactsId = openFoodFactsId
        self.imageURL = imageURL
        self.source = source
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}
