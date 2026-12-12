import Foundation

/// A named serving unit with its precise gram/ml equivalent.
/// Persisted as a Codable array on FoodItem (SwiftData stores Codable value types natively).
/// PERSISTED Codable contract: do NOT rename, retype, add, or drop stored properties without a
/// `.custom` migration stage — every existing `FoodItem.servingOptions` JSON blob decodes through
/// this struct. Locked by `PersistedSchemaStabilityTests.test_ServingOption_codingShape_locked`.
struct ServingOption: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String            // "g", "ml", "Portion", "Stück", "Glas", "EL", "TL", "Tasse"
    var gramEquivalent: Double  // grams (or ml) one unit of this serving represents

    init(id: UUID = UUID(), name: String, gramEquivalent: Double) {
        self.id = id
        self.name = name
        self.gramEquivalent = gramEquivalent
    }
}

extension ServingOption {
    /// The g/ml base unit is the option where one unit equals one gram/ml.
    /// Checking the unit name prevents named 1g servings (e.g. "Tablette = 1 g")
    /// from being misclassified as the raw weight base unit (opening at 100×).
    var isBaseUnit: Bool {
        gramEquivalent == 1 && (name == "g" || name == "ml")
    }
}
