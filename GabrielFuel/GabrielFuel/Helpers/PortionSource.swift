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

// MARK: - Quantity wheel presets, formatting & amount-preserving unit conversion

extension PortionSource {
    /// Wheel presets for the g/ml base unit: a weight stride.
    static let baseUnitQuantityPresets: [Double] = [25, 50, 75, 100, 125, 150, 200, 250, 300, 400, 500]
    /// Wheel presets for a named serving: a fraction-rich list (eighths/thirds/quarters … up to 4×).
    static let servingQuantityPresets: [Double] = [0.125, 0.25, 1.0 / 3.0, 0.5, 2.0 / 3.0, 0.75, 1, 1.5, 2, 3, 4]

    /// Presets for the wheel given the option at `index`: weights for the base unit, fractions for named servings.
    func quantityPresets(forOptionAt index: Int) -> [Double] {
        option(at: index).isBaseUnit ? Self.baseUnitQuantityPresets : Self.servingQuantityPresets
    }

    /// Index of the preset nearest to `target` (0 when `presets` is empty).
    static func closestIndex(in presets: [Double], to target: Double) -> Int {
        var bestIdx = 0, bestDist = Double.infinity
        for (i, v) in presets.enumerated() {
            let d = abs(v - target)
            if d < bestDist { bestDist = d; bestIdx = i }
        }
        return bestIdx
    }

    /// Display label for a wheel quantity: common fractions as 1/8…3/4, whole numbers without a
    /// decimal, anything else compact.
    static func formatQuantity(_ v: Double) -> String {
        let tol = 0.001
        if abs(v - 0.125) < tol { return "1/8" }
        if abs(v - 0.25) < tol { return "1/4" }
        if abs(v - 1.0 / 3.0) < tol { return "1/3" }
        if abs(v - 0.5) < tol { return "1/2" }
        if abs(v - 2.0 / 3.0) < tol { return "2/3" }
        if abs(v - 0.75) < tol { return "3/4" }
        if v == floor(v) { return "\(Int(v))" }
        return String(format: "%g", v)
    }

    /// Snap `target` to the nearest preset for the option at `index`. The raw-weight base unit
    /// tolerates free-typed values that are off-wheel (e.g. "89 g") by passing them through when
    /// they sit more than 0.5 from the nearest preset; named servings always snap.
    func snapQuantity(_ target: Double, forOptionAt index: Int) -> Double {
        let presets = quantityPresets(forOptionAt: index)
        guard !presets.isEmpty else { return target }
        let preset = presets[Self.closestIndex(in: presets, to: target)]
        if option(at: index).isBaseUnit && abs(target - preset) > 0.5 { return target }
        return preset
    }

    /// Amount-preserving unit switch: convert `quantity` of the `from` option into the equivalent
    /// quantity of the `to` option (conserving grams = gramEquivalent × quantity), then snap to the
    /// new unit's presets. Replaces resetting the quantity on a unit change, so "150 g → Stück"
    /// logs the same food amount instead of "150 Stück".
    func convertedQuantity(_ quantity: Double, fromOptionAt fromIndex: Int, toOptionAt toIndex: Int) -> Double {
        let priorGrams = quantity * option(at: fromIndex).gramEquivalent
        let toEquivalent = option(at: toIndex).gramEquivalent
        guard toEquivalent > 0 else { return quantity }
        return snapQuantity(priorGrams / toEquivalent, forOptionAt: toIndex)
    }
}
