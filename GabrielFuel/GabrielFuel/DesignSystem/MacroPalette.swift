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
                bg: adaptive(light: "8B3A4F", dark: "B85F75"),
                fg: adaptive(light: "551E2E", dark: "EFC9D2")
            )
        case .carbs:
            return Pair(
                bg: adaptive(light: "C29032", dark: "DBAA52"),
                fg: adaptive(light: "705017", dark: "F4DFB6")
            )
        case .fat:
            return Pair(
                bg: adaptive(light: "6B3F6E", dark: "9367A0"),
                fg: adaptive(light: "3D2440", dark: "D9C5DD")
            )
        }
    }
}

// MARK: - Adaptive helper (mirrors AppTheme's pattern, kept private here for cohesion)

private func adaptive(light: String, dark: String) -> Color {
    Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
}

private extension UIColor {
    convenience init(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: trimmed).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255
        let g = CGFloat((int >> 8)  & 0xFF) / 255
        let b = CGFloat(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b, alpha: 1)
    }
}
