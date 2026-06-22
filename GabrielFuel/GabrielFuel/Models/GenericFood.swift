import Foundation

/// One curated generic food (raw staple) shipped in the bundled catalog.
/// Per-100 (g or ml) nutrition base, mirroring FoodItem's canonical base.
struct GenericFood: Decodable, Identifiable, Equatable {
    let id: String            // stable catalog id (BLS SBLS code or "core-<slug>")
    let name: String          // German display name, e.g. "Banane"
    let kcal: Double          // per 100 g/ml
    let protein: Double?
    let carbs: Double?
    let fat: Double?
    let sugar: Double?
    let fiber: Double?
    let salt: Double?
    let baseUnit: String      // "g" or "ml"
    let category: String?     // coarse category, e.g. "fruit" (drives icon + genericness boost)
    let defaultServingName: String?   // e.g. "Stück"
    let defaultServingGrams: Double?  // grams for one default serving, e.g. 120

    /// NOVA-equivalent: catalog foods are raw/minimally processed → always group 1.
    var novaGroup: Int { 1 }
}
