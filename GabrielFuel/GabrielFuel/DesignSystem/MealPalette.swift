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
    /// Hour-based default meal. Useful when a logging surface needs to guess
    /// which slot the user most likely means based on the current time.
    /// 00–10 = breakfast, 11–14 = lunch, 15–17 = snack, 18+ = dinner.
    static func suggestedForCurrentTime(_ date: Date = .now) -> MealType {
        let hour = Calendar.current.component(.hour, from: date)
        // Late evening and the night are snacks: a 23:00 bite is not dinner,
        // and a 2:00 fridge raid is not breakfast.
        switch hour {
        case 5...10:  return .breakfast
        case 11...14: return .lunch
        case 15...17: return .snack
        case 18...21: return .dinner
        default:      return .snack
        }
    }

    var pair: Pair {
        switch self {
        case .breakfast:
            return Pair(
                bg: Color(UIColor.adaptive(light: "E08A6F", dark: "EFA38A")),
                fg: Color(UIColor.adaptive(light: "8C4A33", dark: "F2C2B1"))
            )
        case .lunch:
            return Pair(
                bg: Color(UIColor.adaptive(light: "B89968", dark: "D1B583")),
                fg: Color(UIColor.adaptive(light: "6B563A", dark: "EFE0C2"))
            )
        case .dinner:
            return Pair(
                bg: Color(UIColor.adaptive(light: "5E6A8E", dark: "8090B0")),
                fg: Color(UIColor.adaptive(light: "37425E", dark: "D5DCEA"))
            )
        case .snack:
            return Pair(
                bg: Color(UIColor.adaptive(light: "7B8048", dark: "9DA565")),
                fg: Color(UIColor.adaptive(light: "474B26", dark: "DFE3C2"))
            )
        }
    }
}
