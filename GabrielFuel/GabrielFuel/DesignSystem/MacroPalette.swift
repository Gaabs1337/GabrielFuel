import SwiftUI

/// Three macros that travel everywhere macro data surfaces. Used in `MacroStatStrip`,
/// `MacroBarView`, Macro-Trend chart lines, edit-sheet field accents, food-detail chips.
/// Avoids brand-Teal, warning-Red, and Meal-Palette hue ranges.
enum Macro: String, CaseIterable {
    case protein
    case carbs
    case fat

    /// Full display label, used wherever space allows (MacroBarView arcs, edit sheets, detail).
    var label: String {
        switch self {
        case .protein: return "Protein"
        case .carbs:   return "Kohlenhydrate"
        case .fat:     return "Fett"
        }
    }

    /// Compact label for tight contexts (MacroStatStrip cells, MacroPill chips).
    /// "Carbs" is widely understood in German fitness UX and fits tighter rows.
    var shortLabel: String {
        switch self {
        case .protein: return "Protein"
        case .carbs:   return "Carbs"
        case .fat:     return "Fett"
        }
    }

    var pair: Pair {
        switch self {
        case .protein:
            return Pair(
                bg: Color(UIColor.adaptive(light: "8B3A4F", dark: "B85F75")),
                fg: Color(UIColor.adaptive(light: "551E2E", dark: "EFC9D2"))
            )
        case .carbs:
            return Pair(
                bg: Color(UIColor.adaptive(light: "C29032", dark: "DBAA52")),
                fg: Color(UIColor.adaptive(light: "705017", dark: "F4DFB6"))
            )
        case .fat:
            return Pair(
                bg: Color(UIColor.adaptive(light: "6B3F6E", dark: "9367A0")),
                fg: Color(UIColor.adaptive(light: "3D2440", dark: "D9C5DD"))
            )
        }
    }
}

/// A transient, deterministic hand-off from the daily summary into food logging.
/// It contains only today's still-open targets; no recommendation is persisted and
/// no food is logged until the user confirms the regular add-food composer.
struct MacroGapContext: Equatable {
    let proteinRemaining: Double
    let carbsRemaining: Double
    let fatRemaining: Double
    let calorieRemaining: Double
    let initialMacro: Macro

    func remaining(for macro: Macro) -> Double {
        switch macro {
        case .protein: return max(0, proteinRemaining)
        case .carbs: return max(0, carbsRemaining)
        case .fat: return max(0, fatRemaining)
        }
    }

    var availableMacros: [Macro] {
        Macro.allCases.filter { remaining(for: $0) >= 1 }
    }
}
