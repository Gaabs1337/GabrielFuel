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

    /// Converts kcal to kilojoules (1 kcal = 4.184 kJ).
    static func toKilojoules(_ kcal: Double) -> Double {
        kcal * 4.184
    }

    /// Returns a localised display string in the user's preferred energy unit.
    static func formatCalories(_ value: Double, useKJ: Bool) -> String {
        if useKJ {
            return "\(Int(toKilojoules(value).rounded())) kJ"
        }
        return "\(Int(value.rounded())) kcal"
    }

    /// Macro share as a percentage (0–100) of total calories. Returns 0 if no calories logged.
    static func macroPercentage(macro: Double, totalCalories: Double) -> Double {
        guard totalCalories > 0 else { return 0 }
        return (macro / totalCalories) * 100
    }
}
