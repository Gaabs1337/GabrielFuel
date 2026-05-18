import SwiftUI

/// Per-category brand tint for the Stats tab. Used by both the tile grid
/// (every tile has a background gradient in its category's tint) and the
/// detail views (each detail's hero header gets the gradient of the tile that
/// launched it, so a tap-through feels visually continuous).
///
/// Colours are picked to sibling the existing MealPalette tints so the app's
/// visual language stays coherent — Kalorien borrows the breakfast orange,
/// Makros the dinner blue-purple, etc.
enum StatsTint: Hashable {
    case kalorien
    case gewicht
    case makros
    case food
    case adherence
    case adaptive

    var gradient: LinearGradient {
        LinearGradient(
            colors: [base.opacity(0.28), base.opacity(0.08)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Saturated base colour, dark-mode aware. Tile backgrounds use this at
    /// 8-28% opacity via `gradient`; foreground accents (label pills, hero
    /// numbers) use `labelColor` instead so they stay readable on the tinted
    /// surface.
    var base: Color {
        switch self {
        case .kalorien:  return Color(UIColor.adaptive(light: "E08A6F", dark: "EFA38A"))
        case .gewicht:   return Color.seaGlass
        case .makros:    return Color(UIColor.adaptive(light: "5E6A8E", dark: "8090B0"))
        case .food:      return Color(UIColor.adaptive(light: "7B8048", dark: "9DA565"))
        case .adherence: return Color.seaGlass
        case .adaptive:  return Color(UIColor.adaptive(light: "B89968", dark: "D1B583"))
        }
    }

    /// Darker shade for label pills — readable against the gradient.
    var labelColor: Color {
        switch self {
        case .kalorien:  return Color(UIColor.adaptive(light: "8C4A33", dark: "F2C2B1"))
        case .gewicht:   return Color(UIColor.adaptive(light: "0A6E60", dark: "8AEED9"))
        case .makros:    return Color(UIColor.adaptive(light: "37425E", dark: "D5DCEA"))
        case .food:      return Color(UIColor.adaptive(light: "474B26", dark: "DFE3C2"))
        case .adherence: return Color(UIColor.adaptive(light: "0A6E60", dark: "8AEED9"))
        case .adaptive:  return Color(UIColor.adaptive(light: "6B563A", dark: "EFE0C2"))
        }
    }

    /// Human-readable category label shown in the detail-view hero pill.
    var displayName: String {
        switch self {
        case .kalorien:  return "KALORIEN"
        case .gewicht:   return "GEWICHT"
        case .makros:    return "MAKROS"
        case .food:      return "LEBENSMITTEL"
        case .adherence: return "ADHÄRENZ"
        case .adaptive:  return "ADAPTIVE"
        }
    }
}
