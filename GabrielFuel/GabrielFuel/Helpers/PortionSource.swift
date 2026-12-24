import Foundation

/// Normalised view of a food for the portion picker. Backed by a per-100 base
/// + a list of named serving options (g/ml always present as gramEquivalent 1).
struct PortionSource: Equatable {
    let displayName: String
    let caloriesPer100: Double
    let proteinPer100: Double?
    let carbsPer100: Double?
    let fatPer100: Double?
    /// Secondary nutrients per 100 — defaulted so the memberwise init keeps
    /// working for call sites (and tests) that only care about the macro base.
    var sugarPer100: Double? = nil
    var fiberPer100: Double? = nil
    var saltPer100: Double? = nil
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

    /// Secondary-nutrient totals for an absolute gram/ml amount.
    func micros(grams: Double) -> (sugar: Double?, fiber: Double?, salt: Double?) {
        (
            sugar: sugarPer100.map { $0 / 100 * grams },
            fiber: fiberPer100.map { $0 / 100 * grams },
            salt:  saltPer100.map  { $0 / 100 * grams }
        )
    }

    /// Bounds-safe option lookup.
    func option(at index: Int) -> ServingOption {
        guard !servingOptions.isEmpty else { return ServingOption(name: baseUnit, gramEquivalent: 1) }
        return servingOptions[min(max(index, 0), servingOptions.count - 1)]
    }

    /// Sensible opening amount for a fresh log surface: 1 whole serving for a named unit,
    /// or 100 for a raw g/ml base unit (mirrors the "100 g = X kcal" reference). Uses
    /// `option(at:)`, so an out-of-range `defaultServingIndex` is clamped safely.
    var defaultQuantity: Double {
        option(at: defaultServingIndex).isBaseUnit ? 100 : 1
    }

    /// Maps a remembered last-logged portion onto this food's serving options.
    /// If the label matches a known serving option, selects it with the remembered
    /// quantity. For unmatched (legacy/renamed) labels the quantity carries over
    /// ONLY when both the old label and the default unit are the raw g/ml base —
    /// that keeps "250 g" at 250 g, while "3 Portion" whose option was deleted
    /// falls back to the default amount instead of becoming a nonsense "3 g"
    /// (or "250 Portionen" in the opposite direction).
    func selection(forLastServings servings: Double, label: String?) -> (optionIndex: Int, quantity: Double) {
        guard servings > 0 else { return (defaultServingIndex, defaultQuantity) }
        guard let label else {
            // nil = legacy entry from the pre-servingLabel era, where `servings`
            // WAS the portion count — carry it onto the default unit.
            return (defaultServingIndex, servings)
        }
        let normalizedLabel = FoodTextNormalizer.normalize(label)
        if let idx = servingOptions.firstIndex(where: {
            FoodTextNormalizer.normalize($0.name) == normalizedLabel
        }) {
            return (idx, servings)
        }
        // Unmatched NAMED label (deleted/renamed option): carry the quantity over
        // only when both the old label and the default unit are the raw g/ml base
        // — that keeps "250 g" at 250 g, while "3 Portion" whose option vanished
        // falls back to the default amount instead of becoming a nonsense "3 g".
        if normalizedLabel == FoodTextNormalizer.normalize(baseUnit),
           option(at: defaultServingIndex).isBaseUnit {
            return (defaultServingIndex, servings)
        }
        return (defaultServingIndex, defaultQuantity)
    }
}

extension PortionSource {
    init(foodItem: FoodItem) {
        displayName = foodItem.name
        caloriesPer100 = foodItem.caloriesPer100
        proteinPer100 = foodItem.proteinPer100
        carbsPer100 = foodItem.carbsPer100
        fatPer100 = foodItem.fatPer100
        sugarPer100 = foodItem.sugarPer100
        fiberPer100 = foodItem.fiberPer100
        saltPer100 = foodItem.saltPer100
        baseUnit = foodItem.baseUnit
        servingOptions = foodItem.servingOptions
        defaultServingIndex = foodItem.defaultServingIndex
    }

    init(offProduct product: OFFProduct) {
        displayName = product.displayName
        caloriesPer100 = product.caloriesPer100g
        proteinPer100 = product.proteinPer100g
        carbsPer100 = product.carbsPer100g
        fatPer100 = product.fatPer100g
        sugarPer100 = product.sugarPer100g
        fiberPer100 = product.fiberPer100g
        saltPer100 = product.saltPer100g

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

    /// Parses an OFF serving string into a gram/ml amount + base unit + optional named-unit label.
    /// "30g" → (30, "g", nil); "1 biscuit (30g)" → (30, "g", "Portion"); "250 ml" → (250, "ml", nil);
    /// "0,5 l" → (500, "ml", nil); "33 cl" → (330, "ml", nil); "2 dl" → (200, "ml", nil);
    /// nil/unparseable → (nil, "g", nil).
    static func parseServing(_ s: String?) -> (grams: Double?, baseUnit: String, unitLabel: String?) {
        guard let s = s, !s.isEmpty else { return (nil, "g", nil) }
        let lower = s.lowercased()
        let hasNamedUnit = s.contains("(")
        let unitLabel: String? = hasNamedUnit ? "Portion" : nil

        func parseNumber(_ sub: Substring) -> Double? {
            Double(sub.replacingOccurrences(of: ",", with: "."))
        }

        // Liquid volume tokens: ml / milliliter / cl / dl / l / liter
        if let m = lower.firstMatch(of: /([0-9]+(?:[.,][0-9]+)?)\s*(?:ml|millilit(?:er|re))\b/),
           let v = parseNumber(m.output.1) {
            return (v, "ml", unitLabel)
        }
        if let m = lower.firstMatch(of: /([0-9]+(?:[.,][0-9]+)?)\s*cl\b/),
           let v = parseNumber(m.output.1) {
            return (v * 10, "ml", unitLabel)
        }
        if let m = lower.firstMatch(of: /([0-9]+(?:[.,][0-9]+)?)\s*dl\b/),
           let v = parseNumber(m.output.1) {
            return (v * 100, "ml", unitLabel)
        }
        if let m = lower.firstMatch(of: /([0-9]+(?:[.,][0-9]+)?)\s*(?:l|liter|litre)\b/),
           let v = parseNumber(m.output.1) {
            return (v * 1000, "ml", unitLabel)
        }
        if lower.contains("ml") || lower.contains("milliliter") || lower.contains("millilitre") {
            return (nil, "ml", unitLabel)
        }
        let grams = lower.firstMatch(of: /([0-9]+(?:[.,][0-9]+)?)\s*g\b/)
            .flatMap { parseNumber($0.output.1) }
        return (grams, "g", unitLabel)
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
        return String(german: "%g", v)
    }

    /// Unicode vulgar-fraction glyph for a wheel fraction (⅛ ¼ ⅓ ½ ⅔ ¾), or `nil` for whole
    /// numbers and anything off the fraction grid. Used by the composing-wheel labels and the
    /// hero readout to render "1½" instead of "1.5".
    static func fractionGlyph(_ v: Double) -> String? {
        let tol = 0.001
        if abs(v - 0.125) < tol { return "⅛" }
        if abs(v - 0.25) < tol { return "¼" }
        if abs(v - 1.0 / 3.0) < tol { return "⅓" }
        if abs(v - 0.5) < tol { return "½" }
        if abs(v - 2.0 / 3.0) < tol { return "⅔" }
        if abs(v - 0.75) < tol { return "¾" }
        return nil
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

// MARK: - Composing digit wheels: a multi-column quantity picker (YAZIO-style)

/// A multi-column wheel picker whose output is the **sum of one pick per column** — the user
/// composes an exact quantity from coarse→fine columns without ever touching a keyboard:
/// grams = hundreds + tens + ones (exact to 1 g); a named serving = whole + fraction (e.g. 1½).
/// Pure value type; the SwiftUI wheel view renders the columns and reports selected indices back.
struct WheelSet: Equatable {
    /// Ascending value lists, coarsest column first
    /// (e.g. `[[0,100,…,900],[0,10,…,90],[0,…,9]]` for grams).
    let columns: [[Double]]

    /// Per-column selected indices whose summed value is the **nearest representable** to `value`
    /// (one pick per column). Exact composites resolve exactly — 137 → [100, 30, 7], 1.5 → [1, ½] —
    /// while off-grid input snaps to the closest sum: a typed 137.6 → 138 g, and 0.9 servings → a
    /// whole 1 (nearer than 3/4, which a per-column greedy floor would wrongly clamp to). Values above
    /// the composable maximum clamp to it (1500 g → 999 g). Ties resolve toward the lower sum.
    ///
    /// Brute-forces every column combination; the wheel sets are tiny (grams 10×10×10, servings 21×7)
    /// so this is trivially cheap and avoids the greedy carry bug at column boundaries.
    func indices(for value: Double) -> [Int] {
        guard !columns.isEmpty else { return [] }
        var best = [Int](repeating: 0, count: columns.count)
        var bestDist = Double.infinity
        func search(_ col: Int, _ picks: [Int], _ sum: Double) {
            if col == columns.count {
                let d = abs(sum - value)
                if d < bestDist { bestDist = d; best = picks }
                return
            }
            for (i, v) in columns[col].enumerated() {
                search(col + 1, picks + [i], sum + v)
            }
        }
        search(0, [], 0)
        return best
    }

    /// Sum of the picked value in each column (indices clamped into range).
    func value(forIndices indices: [Int]) -> Double {
        var sum = 0.0
        for (i, col) in columns.enumerated() where !col.isEmpty {
            let raw = i < indices.count ? indices[i] : 0
            sum += col[min(max(raw, 0), col.count - 1)]
        }
        return sum
    }

    /// Largest quantity directly composable on the drums.
    var maxValue: Double {
        columns.reduce(0) { $0 + ($1.last ?? 0) }
    }
}

extension PortionSource {
    /// Grams composed from hundreds (0…900) × tens (0…90) × ones (0…9): exact to 1 g, max 999 g.
    static let gramsWheelSet = WheelSet(columns: [
        stride(from: 0, through: 900, by: 100).map(Double.init),
        stride(from: 0, through: 90, by: 10).map(Double.init),
        stride(from: 0, through: 9, by: 1).map(Double.init)
    ])

    /// Named-serving quantity composed from whole (0…20) × fraction (0, ⅛, ¼, ⅓, ½, ⅔, ¾).
    static let servingsWheelSet = WheelSet(columns: [
        stride(from: 0, through: 20, by: 1).map(Double.init),
        [0, 0.125, 0.25, 1.0 / 3.0, 0.5, 2.0 / 3.0, 0.75]
    ])

    /// The composing-wheel set for the option at `index`: gram digits for the raw base unit,
    /// whole + fraction for a named serving.
    func wheelSet(forOptionAt index: Int) -> WheelSet {
        option(at: index).isBaseUnit ? Self.gramsWheelSet : Self.servingsWheelSet
    }
}

extension FoodItem {
    /// A logged amount ("150" of "g") as multiples of the default serving, the
    /// unit recipe ingredients are stored in.
    func defaultServings(forLogged servings: Double, label: String?) -> Double {
        let source = PortionSource(foodItem: self)
        let logged = source.selection(forLastServings: servings, label: label)
        let grams = logged.quantity * source.option(at: logged.optionIndex).gramEquivalent
        return grams / max(defaultServing.gramEquivalent, 1e-9)
    }
}

extension RecipeIngredient {
    /// `servings`, unless it contradicts the stored calories: meals saved from the
    /// diary used to keep "150 g" as 150 servings. The calories were always right.
    var consistentServings: Double {
        guard let perServing = foodItem?.caloriesPerServing, perServing > 0, calories > 0 else { return servings }
        let ratio = calories / (perServing * max(servings, 1e-9))
        return ratio > 1.5 || ratio < 1 / 1.5 ? calories / perServing : servings
    }
}
