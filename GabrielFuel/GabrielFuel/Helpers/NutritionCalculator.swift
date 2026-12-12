import Foundation

/// Pure calculation helpers. No state, no side effects — safe to call from any context.
enum NutritionCalculator {
    static func calories(for item: FoodItem, servings: Double) -> Double {
        item.caloriesPerServing * servings
    }

    static func protein(for item: FoodItem, servings: Double) -> Double? {
        item.proteinPerServing.map { $0 * servings }
    }

    static func carbs(for item: FoodItem, servings: Double) -> Double? {
        item.carbsPerServing.map { $0 * servings }
    }

    static func fat(for item: FoodItem, servings: Double) -> Double? {
        item.fatPerServing.map { $0 * servings }
    }

    static func totalCalories(from entries: [LogEntry]) -> Double {
        entries.reduce(0) { $0 + $1.calories }
    }

    static func totalProtein(from entries: [LogEntry]) -> Double {
        entries.compactMap(\.protein).reduce(0, +)
    }

    static func totalCarbs(from entries: [LogEntry]) -> Double {
        entries.compactMap(\.carbs).reduce(0, +)
    }

    static func totalFat(from entries: [LogEntry]) -> Double {
        entries.compactMap(\.fat).reduce(0, +)
    }

    static func totalSugar(from entries: [LogEntry]) -> Double {
        entries.compactMap(\.sugar).reduce(0, +)
    }

    static func totalFiber(from entries: [LogEntry]) -> Double {
        entries.compactMap(\.fiber).reduce(0, +)
    }

    static func totalSalt(from entries: [LogEntry]) -> Double {
        entries.compactMap(\.salt).reduce(0, +)
    }

    /// Converts kcal to kilojoules (1 kcal = 4.184 kJ).
    static func toKilojoules(_ kcal: Double) -> Double {
        kcal * 4.184
    }

    /// Rounded display integer in the user's preferred energy unit.
    static func displayEnergy(_ kcal: Double, useKJ: Bool) -> Int {
        guard kcal.isFinite else { return 0 }
        let raw = useKJ ? toKilojoules(kcal) : kcal
        return Int(raw.rounded())
    }

    /// Unit suffix for the user's preferred energy unit.
    static func energyUnit(useKJ: Bool) -> String {
        useKJ ? "kJ" : "kcal"
    }

    /// Spoken unit name for VoiceOver in German.
    static func spokenEnergyUnit(useKJ: Bool) -> String {
        useKJ ? "Kilojoule" : "Kilokalorien"
    }

    /// Returns a localised display string in the user's preferred energy unit.
    static func formatCalories(_ value: Double, useKJ: Bool) -> String {
        "\(displayEnergy(value, useKJ: useKJ)) \(energyUnit(useKJ: useKJ))"
    }

    /// Returns a grouped localised display string (e.g. "1.800 kcal" / "7.531 kJ").
    static func formatGroupedCalories(_ value: Double, useKJ: Bool) -> String {
        "\(displayEnergy(value, useKJ: useKJ).formatted()) \(energyUnit(useKJ: useKJ))"
    }

    /// Macro share as a percentage (0–100) of total calories. Returns 0 if no calories logged.
    static func macroPercentage(macro: Double, totalCalories: Double) -> Double {
        guard totalCalories > 0 else { return 0 }
        return (macro / totalCalories) * 100
    }
}

/// Compact secondary-nutrient line ("Zucker 12g · Ballaststoffe 3g · Salz 0,5g").
/// Returns nil when no value is present so callers can hide the row entirely.
enum MicroSummaryLine {
    static func text(sugar: Double?, fiber: Double?, salt: Double?) -> String? {
        var parts: [String] = []
        if let s = sugar { parts.append("Zucker \(format(s))") }
        if let f = fiber { parts.append("Ballaststoffe \(format(f))") }
        if let sa = salt { parts.append("Salz \(format(sa))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func format(_ v: Double) -> String {
        if v == v.rounded() { return "\(Int(v))g" }
        return String(format: "%.1fg", v).replacingOccurrences(of: ".", with: ",")
    }
}
