import Foundation

/// A named serving unit with its precise gram/ml equivalent.
/// Persisted as a Codable array on FoodItem (SwiftData stores Codable value types natively).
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
    var isBaseUnit: Bool { gramEquivalent == 1 }
}
