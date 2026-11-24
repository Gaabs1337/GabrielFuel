import Foundation

/// One curated generic food (raw staple) shipped in the bundled catalog.
/// Per-100 (g or ml) nutrition base, mirroring FoodItem's canonical base.
struct GenericFood: Decodable, Identifiable, Equatable, Sendable {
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
    /// Exact GTIN for source-verified packaged products, when published.
    var barcode: String? = nil
    /// Provenance is bundled with each row so it is available without a network call.
    var dataStatus: String? = nil
    var sourceName: String? = nil
    var sourceURL: String? = nil
    var dataNote: String? = nil
    /// The full official name when `name` was shortened for display, so long
    /// BLS wording ("Salzlakenkäse … Hirtenkäse …") still matches a search.
    var searchAliases: [String]? = nil

    /// Only BLS/core rows are known generic staples. Curated dishes, restaurant
    /// items and packaged brands have no audited NOVA value, so do not invent one.
    var novaGroup: Int? { isGenericStaple ? 1 : nil }

    var isGenericStaple: Bool {
        !id.hasPrefix("dish-") && !id.hasPrefix("ff-") && !id.hasPrefix("br-")
    }
}
