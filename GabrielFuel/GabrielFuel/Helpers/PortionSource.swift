import Foundation

/// Normalised view of "one portion of this food" used by `PortionPickerCard`.
/// Bridges local `FoodItem` and remote `OFFProduct` to a single model so the
/// portion picker doesn't have to branch internally — the only thing the picker
/// then needs from the caller is a `Double` factor binding (multiplier on one
/// portion).
struct PortionSource: Equatable {
    let displayName: String
    /// kcal for 1 × portion.
    let kcalPerPortion: Double
    let proteinPerPortion: Double?
    let carbsPerPortion: Double?
    let fatPerPortion: Double?
    /// Numeric size of one portion, e.g. 100 (for "100g") or 30 (for "1 Stück (30g)").
    let portionSize: Double
    /// Unit string shown to the user: "g", "ml", "Stück", "Tasse", …
    let portionUnit: String

    /// True iff portionUnit is a weight/volume unit — only then does it make sense
    /// to let the user switch into a grams-based wheel. For "Stück"/"Tasse"/etc the
    /// piece count is the only sensible reference, so the picker hides the
    /// switcher and stays in portion mode.
    var allowsGramsMode: Bool {
        let u = portionUnit.lowercased()
        return ["g", "gr", "gm", "gramm", "gramme", "grams",
                "ml", "milliliter", "millilitre", "millilitre"].contains(u)
    }

    /// Multiplies the per-portion values by `factor` so the picker / save path can
    /// emit a single totals tuple for whatever quantity the user dialed in.
    func totals(factor: Double) -> (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        (
            kcal: kcalPerPortion * factor,
            protein: proteinPerPortion.map { $0 * factor },
            carbs: carbsPerPortion.map { $0 * factor },
            fat: fatPerPortion.map { $0 * factor }
        )
    }
}

extension PortionSource {
    init(foodItem: FoodItem) {
        self.displayName = foodItem.name
        self.kcalPerPortion = foodItem.caloriesPerServing
        self.proteinPerPortion = foodItem.proteinPerServing
        self.carbsPerPortion = foodItem.carbsPerServing
        self.fatPerPortion = foodItem.fatPerServing
        self.portionSize = max(foodItem.servingSize, 1)
        self.portionUnit = foodItem.servingUnit
    }

    init(offProduct product: OFFProduct) {
        self.displayName = product.name
        let parsed = Self.parseServingSize(product.servingSize)
        self.portionSize = parsed.size
        self.portionUnit = parsed.unit
        // OFF only exposes per-100g values; project them onto one portion so the
        // picker reasons in the same units regardless of source.
        let portionScale = parsed.size / 100.0
        self.kcalPerPortion = product.caloriesPer100g * portionScale
        self.proteinPerPortion = product.proteinPer100g.map { $0 * portionScale }
        self.carbsPerPortion = product.carbsPer100g.map { $0 * portionScale }
        self.fatPerPortion = product.fatPer100g.map { $0 * portionScale }
    }

    /// Splits an OFF serving_size string like "30 g" or "1 biscuit (30g)" into a
    /// numeric size and unit. Falls back to 100g if the string is missing or
    /// unparseable — matches the legacy behaviour in `FoodDatabaseViewModel`.
    private static func parseServingSize(_ s: String?) -> (size: Double, unit: String) {
        guard let s = s else { return (100, "g") }
        let num = Double(s.filter { $0.isNumber || $0 == "." }) ?? 0
        let units = s.filter { $0.isLetter }
        let size = num > 0 ? num : 100
        let unit = units.isEmpty ? "g" : units
        return (size, unit)
    }
}
