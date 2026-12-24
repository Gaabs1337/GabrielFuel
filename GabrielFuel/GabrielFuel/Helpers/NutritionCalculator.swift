import Observation
import SwiftUI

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

extension String {
    /// `String(format:)` with a decimal comma ("82,4 kg"). The app is German; the
    /// plain version always prints a point.
    init(german format: String, _ arguments: CVarArg...) {
        self.init(format: format, locale: Locale(identifier: "de_DE"), arguments: arguments)
    }
}

/// Energy in the unit the user picked in Settings. Everything is stored and
/// calculated in kcal; only what is shown or typed goes through here.
///
/// Reading it in a view body observes the choice, so every open screen follows
/// the switch. It is kept in UserDefaults because Siri runs without any view.
enum Energy {
    @Observable
    final class Preference {
        static let key = "energyUsesKilojoules"
        var useKJ = UserDefaults.standard.bool(forKey: key) {
            didSet { UserDefaults.standard.set(useKJ, forKey: Self.key) }
        }
    }
    private static let preference = Preference()

    static var useKJ: Bool {
        get { preference.useKJ }
        set { if preference.useKJ != newValue { preference.useKJ = newValue } }
    }

    static var unit: String { NutritionCalculator.energyUnit(useKJ: useKJ) }
    static var spokenUnit: String { NutritionCalculator.spokenEnergyUnit(useKJ: useKJ) }
    /// For charts, which scale their own axis.
    static func value(_ kcal: Double) -> Double { useKJ ? NutritionCalculator.toKilojoules(kcal) : kcal }
    static func rounded(_ kcal: Double) -> Int { NutritionCalculator.displayEnergy(kcal, useKJ: useKJ) }
    /// What is left of the goal, rounded like the ring on Home (each part on its
    /// own), so no two screens differ by 1 kJ. Negative when over.
    static func remaining(goal: Double, eaten: Double) -> Int {
        rounded(goal.rounded()) - rounded(eaten.rounded())
    }
    /// "1.800"
    static func number(_ kcal: Double) -> String { rounded(kcal).formatted() }
    /// "1.800 kcal"
    static func text(_ kcal: Double) -> String { "\(number(kcal)) \(unit)" }
    /// "1800 Kilokalorien", for VoiceOver and Siri.
    static func spoken(_ kcal: Double) -> String { "\(rounded(kcal)) \(spokenUnit)" }

    /// A number the user typed in the shown unit, as kcal.
    static func kcal(fromInput value: Double) -> Double { useKJ ? value / NutritionCalculator.toKilojoules(1) : value }

    /// Lets a number field show and edit a kcal value in the chosen unit.
    static func field(_ kcal: Binding<Double>) -> Binding<Double> {
        guard useKJ else { return kcal }
        return Binding(
            get: { value(kcal.wrappedValue).rounded() },
            set: { typed in
                // Fields also commit untouched numbers; those must not drift.
                guard typed != value(kcal.wrappedValue).rounded() else { return }
                kcal.wrappedValue = self.kcal(fromInput: typed)
            }
        )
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
        return String(german: "%.1fg", v)
    }
}
