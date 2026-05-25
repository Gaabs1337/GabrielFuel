import Foundation

/// Normalised view of a food for the portion picker. Backed by a per-100 base
/// + a list of named serving options (g/ml always present as gramEquivalent 1).
struct PortionSource: Equatable {
    let displayName: String
    let caloriesPer100: Double
    let proteinPer100: Double?
    let carbsPer100: Double?
    let fatPer100: Double?
    let baseUnit: String
    let servingOptions: [ServingOption]
    let defaultServingIndex: Int

    /// Totals for an absolute gram/ml amount.
    func totals(grams: Double) -> (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        (
            kcal:    caloriesPer100 / 100 * grams,
            protein: proteinPer100.map { $0 / 100 * grams },
            carbs:   carbsPer100.map   { $0 / 100 * grams },
            fat:     fatPer100.map     { $0 / 100 * grams }
        )
    }

    /// Bounds-safe option lookup.
    func option(at index: Int) -> ServingOption {
        guard !servingOptions.isEmpty else { return ServingOption(name: baseUnit, gramEquivalent: 1) }
        return servingOptions[min(max(index, 0), servingOptions.count - 1)]
    }
}

extension PortionSource {
    init(foodItem: FoodItem) {
        displayName = foodItem.name
        caloriesPer100 = foodItem.caloriesPer100
        proteinPer100 = foodItem.proteinPer100
        carbsPer100 = foodItem.carbsPer100
        fatPer100 = foodItem.fatPer100
        baseUnit = foodItem.baseUnit
        servingOptions = foodItem.servingOptions
        defaultServingIndex = foodItem.defaultServingIndex
    }

    init(offProduct product: OFFProduct) {
        displayName = product.name
        caloriesPer100 = product.caloriesPer100g
        proteinPer100 = product.proteinPer100g
        carbsPer100 = product.carbsPer100g
        fatPer100 = product.fatPer100g

        let parsed = PortionSource.parseServing(product.servingSize)
        baseUnit = parsed.baseUnit
        var opts = [ServingOption(name: parsed.baseUnit, gramEquivalent: 1)]
        if let g = parsed.grams, g > 0 {
            opts.append(ServingOption(name: parsed.unitLabel ?? "Portion", gramEquivalent: g))
            defaultServingIndex = 1
        } else {
            defaultServingIndex = 0
        }
        servingOptions = opts
    }

    /// Parses an OFF serving string into a gram amount + base unit + optional named-unit label.
    /// "30g" → (30, "g", nil); "1 biscuit (30g)" → (30, "g", "Portion"); "250 ml" → (250, "ml", nil);
    /// nil/unparseable → (nil, "g", nil).
    static func parseServing(_ s: String?) -> (grams: Double?, baseUnit: String, unitLabel: String?) {
        guard let s = s, !s.isEmpty else { return (nil, "g", nil) }
        let lower = s.lowercased()
        let isMl = lower.contains("ml") || lower.contains("milliliter") || lower.contains("millilitre")
        let baseUnit = isMl ? "ml" : "g"
        // Prefer the number directly preceding the chosen unit token ("g" or "ml"),
        // so "100g (3.5oz)" → 100 (not 3.5) and "1 portion" → nil (no g/ml token).
        let grams: Double?
        if isMl {
            grams = lower.firstMatch(of: /([0-9]+(?:[.,][0-9]+)?)\s*ml\b/)
                .flatMap { Double($0.output.1.replacingOccurrences(of: ",", with: ".")) }
        } else {
            grams = lower.firstMatch(of: /([0-9]+(?:[.,][0-9]+)?)\s*g\b/)
                .flatMap { Double($0.output.1.replacingOccurrences(of: ",", with: ".")) }
        }
        // A parenthetical (e.g. "1 biscuit (30g)") signals a named portion.
        let hasNamedUnit = s.contains("(")
        let unitLabel: String? = hasNamedUnit ? "Portion" : nil
        return (grams, baseUnit, unitLabel)
    }
}
