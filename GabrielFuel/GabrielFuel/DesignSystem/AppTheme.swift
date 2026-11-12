import SwiftUI

// MARK: - Adaptive Color Helpers

/// Shared module-internal helper used by AppTheme, MealPalette, and MacroPalette.
/// Consolidated in Stage 11 audit fix M-2 — previously duplicated across three files.
extension UIColor {
    static func adaptive(light: String, dark: String) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }

    convenience init(hex: String) {
        let hex = hex.trimmingCharacters(in: .alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255
        let g = CGFloat((int >> 8)  & 0xFF) / 255
        let b = CGFloat(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b, alpha: 1)
    }
}

// MARK: - Design Tokens

extension Color {
    static let bgPrimary     = Color(UIColor.adaptive(light: "FFFFFF", dark: "0A0A0A"))
    static let bgSecondary   = Color(UIColor.adaptive(light: "F2F2F7", dark: "141414"))
    static let bgTertiary    = Color(UIColor.adaptive(light: "E5E5EA", dark: "1E1E1E"))
    /// Sea Glass Teal — primary brand tint for GabrielFuel.
    static let seaGlass      = Color(UIColor.adaptive(light: "0E9F8A", dark: "3FCBAE"))
    static let seaGlassDim   = Color.seaGlass.opacity(0.12)
    /// Brighter SeaGlass for "glowing" controls (e.g. the Home weight stepper).
    /// Falls back to the standard tint in light mode so it doesn't blow out.
    static let seaGlassGlow  = Color(UIColor.adaptive(light: "0E9F8A", dark: "5FE0C6"))
    /// Apple Health signature red — used for HealthKit-related UI so the
    /// brand association is immediately recognisable.
    static let healthKitRed  = Color(hex: "FB2D54")
    /// Warning / destructive accent (softer than HealthKit red) for
    /// confirmation prompts and out-of-bounds states.
    static let warningRed    = Color(UIColor.adaptive(light: "E04B5C", dark: "F26B7A"))
    static let themeBorder   = Color(UIColor.adaptive(light: "D1D1D6", dark: "2A2A2A"))
    static let textPrimary   = Color(UIColor.adaptive(light: "1C1C1E", dark: "F5F5F5"))
    static let textSecondary = Color(UIColor.adaptive(light: "6C6C70", dark: "888888"))
    // Tertiary copy is still visually quieter than body text, but remains readable.
    // The previous dark value (#444) disappeared against #0A0A0A on real devices
    // and was used for meaningful units, portions and tab labels in 80+ places.
    static let textTertiary  = Color(UIColor.adaptive(light: "6C6C70", dark: "7A7A80"))

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: .alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Typography Tokens
//
// Centralised so the rest of the app can stop reaching for `.font(.title)`
// directly. All display surfaces use SF Pro Rounded + Heavy/Bold to echo
// the ExerciseThumbnail's letter-tile DNA.

extension Font {
    // Each token is an iOS text style whose default size matches the original
    // fixed size, so the app looks unchanged at the standard setting but grows
    // with Dynamic Type (Einstellungen → Anzeige & Helligkeit → Textgröße).

    /// Hero-screen title (Onboarding, big page titles). 34 pt.
    static let appHero        = Font.system(.largeTitle, design: .rounded, weight: .heavy)
    /// Active-Workout / centred screen title. 22 pt.
    static let appTitle       = Font.system(.title2, design: .rounded, weight: .heavy)
    /// Section-header / card title. 17 pt.
    static let appHeadline    = Font.system(.headline, design: .rounded, weight: .bold)
    /// Body in onboarding subtitles, longer copy. 15 pt.
    static let appBody        = Font.system(.subheadline, design: .rounded, weight: .medium)
    /// Big mono digits used in timers and headline stats. 28 pt.
    static let appNumericLg   = Font.system(.title, design: .rounded, weight: .heavy).monospacedDigit()
    /// Inline mono digits (set rows, ghost-prev). 13 pt.
    static let appNumericSm   = Font.system(.footnote, design: .rounded, weight: .semibold).monospacedDigit()
    /// Pill / chip / muscle-tag label. 11 pt.
    static let appPill        = Font.system(.caption2, design: .rounded, weight: .heavy)
    /// Caption-equivalent (helper text). 12 pt.
    static let appCaption     = Font.system(.caption, design: .rounded, weight: .medium)
}

// MARK: - Layout & Motion Tokens

/// A deliberately small scale keeps related surfaces visibly related. Values
/// outside this set should be reserved for one-off geometry such as charts.
enum AppRadius {
    static let compact: CGFloat = 10
    static let control: CGFloat = 12
    static let card: CGFloat = 16
    static let hero: CGFloat = 22
}

enum AppSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
}

enum AppMotion {
    static let quick = Animation.easeInOut(duration: 0.2)
    static let responsive = Animation.spring(response: 0.34, dampingFraction: 0.84)
}

/// Premium controls acknowledge touch without the exaggerated bounce that makes
/// a nutrition utility feel playful or unstable.
struct PremiumPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(AppMotion.quick, value: configuration.isPressed)
    }
}

// MARK: - Card Modifier

/// Standard "premium" card chrome used across the app. 16pt continuous radius,
/// `bgSecondary` fill, hairline white-6% inset stroke that reads as a "glass edge"
/// in dark mode and effectively invisible in light mode (the bgSecondary↔bgPrimary
/// contrast alone defines the card boundary there — editorial subtlety, not a bug).
struct PremiumCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(Color.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                    )
            )
    }
}

extension View {
    func premiumCard() -> some View {
        modifier(PremiumCard())
    }

    /// Grows the tap area of a small control to Apple's 44×44 pt minimum without
    /// changing its look or the surrounding layout. Apply inside a Button label,
    /// after the visual frame.
    func minimumTapArea(visualSize: CGFloat) -> some View {
        let inset = max(0, (44 - visualSize) / 2)
        return padding(inset)
            .contentShape(Rectangle())
            .padding(-inset)
    }
}
