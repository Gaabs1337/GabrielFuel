import SwiftUI

/// A foreground / background pair tuned for legibility against `bgPrimary` in
/// both color schemes. Shared between MealPalette (categorical, time-of-day)
/// and MacroPalette (data-viz, food-coded).
struct Pair {
    let bg: Color
    let fg: Color
}

/// Atmospheric tones evoking time-of-day. Used in `MealSlotView` background tint,
/// `MealPill`, day-segment breakdowns. Intentionally avoids the brand-Teal family
/// and the warning-Red family.
extension MealType {
    /// Hour-based default meal for the centre tab-button entry point. Used by
    /// `AddFoodActionSheet` routing so the user lands in the slot that matches
    /// the time of day they tapped "+".
    /// 00–10 = breakfast, 11–14 = lunch, 15–17 = snack, 18+ = dinner.
    static func suggestedForCurrentTime(_ date: Date = .now) -> MealType {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 0...10:  return .breakfast
        case 11...14: return .lunch
        case 15...17: return .snack
        default:      return .dinner
        }
    }

    var pair: Pair {
        switch self {
        case .breakfast:
            return Pair(
                bg: adaptive(light: "E08A6F", dark: "EFA38A"),
                fg: adaptive(light: "8C4A33", dark: "F2C2B1")
            )
        case .lunch:
            return Pair(
                bg: adaptive(light: "B89968", dark: "D1B583"),
                fg: adaptive(light: "6B563A", dark: "EFE0C2")
            )
        case .dinner:
            return Pair(
                bg: adaptive(light: "5E6A8E", dark: "8090B0"),
                fg: adaptive(light: "37425E", dark: "D5DCEA")
            )
        case .snack:
            return Pair(
                bg: adaptive(light: "7B8048", dark: "9DA565"),
                fg: adaptive(light: "474B26", dark: "DFE3C2")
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
