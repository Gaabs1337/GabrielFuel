import SwiftUI
import UIKit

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
    /// Card / grouped surface (alias of `bgSecondary`).
    static let surface1      = Color.bgSecondary
    /// Raised element on a card: chips, segmented selection (alias of `bgTertiary`).
    static let surface2      = Color.bgTertiary
    /// Sea Glass Teal — primary brand tint for GabrielFuel.
    static let seaGlass      = Color(UIColor.adaptive(light: "0E9F8A", dark: "3FCBAE"))
    static let seaGlassDim   = Color.seaGlass.opacity(0.12)
    /// Sea Glass tuned for TEXT on `bgPrimary` or soft tinted pills: clears WCAG AA
    /// in light mode (5.1:1 on white) while keeping luminous mint in dark mode.
    static let seaGlassOnTint = Color(UIColor.adaptive(light: "0A7B6A", dark: "5FE0C6"))
    /// High-contrast ink on filled `seaGlass` controls: white on light teal,
    /// deep pine on bright dark-mode teal (>10:1 in dark, >3.5:1 large/bold in light).
    static let onAccent      = Color(UIColor.adaptive(light: "FFFFFF", dark: "051A16"))
    /// Brighter SeaGlass for "glowing" controls (e.g. the Home weight stepper).
    /// Falls back to the standard tint in light mode so it doesn't blow out.
    static let seaGlassGlow  = Color(UIColor.adaptive(light: "0E9F8A", dark: "5FE0C6"))
    /// Apple Health signature red — used for HealthKit-related UI so the
    /// brand association is immediately recognisable.
    static let healthKitRed  = Color(hex: "FB2D54")
    /// Warning / destructive accent (softer than HealthKit red) for
    /// confirmation prompts and out-of-bounds states.
    static let warningRed    = Color(UIColor.adaptive(light: "E04B5C", dark: "F26B7A"))
    /// WCAG AA destructive action red on both light and dark surfaces.
    static let destructive   = Color(UIColor.adaptive(light: "C8231A", dark: "FF453A"))
    /// Adaptive hairline for card/chip outlines: faint white edge on dark surfaces,
    /// faint dark edge on light ones (white-on-white strokes vanish in light mode).
    static let hairline      = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.08)
        : UIColor(white: 0, alpha: 0.08) })
    /// Rule between rows lying on the page.
    static let rule          = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.11)
        : UIColor(white: 0, alpha: 0.12) })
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
// directly. All display surfaces use SF Pro Rounded + Heavy/Bold.

extension Font {
    // Each token is an iOS text style whose default size matches the original
    // fixed size, so the app looks unchanged at the standard setting but grows
    // with Dynamic Type (Einstellungen → Anzeige & Helligkeit → Textgröße).

    /// Hero-screen title (Onboarding, big page titles). 34 pt.
    static let appHero        = Font.system(.largeTitle, design: .rounded, weight: .heavy)
    /// Centred / sheet screen title. 22 pt.
    static let appTitle       = Font.system(.title2, design: .rounded, weight: .heavy)
    /// Section-header / card title. 17 pt.
    static let appHeadline    = Font.system(.headline, design: .rounded, weight: .bold)
    /// Body in onboarding subtitles, longer copy. 15 pt.
    static let appBody        = Font.system(.subheadline, design: .rounded, weight: .medium)
    /// Label of a filled or prominent button.
    static let appButton      = Font.system(.body, design: .rounded, weight: .semibold)
    /// Big mono digits used in timers and headline stats. 28 pt.
    static let appNumericLg   = Font.system(.title, design: .rounded, weight: .heavy).monospacedDigit()
    /// Inline mono digits (macros, meal totals). 13 pt.
    static let appNumericSm   = Font.system(.footnote, design: .rounded, weight: .semibold).monospacedDigit()
    /// Pill / chip / tag label. 11 pt.
    static let appPill        = Font.system(.caption2, design: .rounded, weight: .heavy)
    /// Caption-equivalent (helper text). 12 pt.
    static let appCaption     = Font.system(.caption, design: .rounded, weight: .medium)
}

// MARK: - Scaled fixed sizes

/// A fixed design point size that still follows Dynamic Type: identical to
/// `.system(size:weight:design:)` at the default text size, scaled like
/// `relativeTo` above and below it.
struct ScaledSystemFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let monospacedDigit: Bool

    init(
        size: CGFloat,
        weight: Font.Weight,
        design: Font.Design,
        relativeTo textStyle: Font.TextStyle,
        monospacedDigit: Bool
    ) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
        self.weight = weight
        self.design = design
        self.monospacedDigit = monospacedDigit
    }

    func body(content: Content) -> some View {
        let font = Font.system(size: size, weight: weight, design: design)
        content.font(monospacedDigit ? font.monospacedDigit() : font)
    }
}

// MARK: - Layout & Motion Tokens

/// A deliberately small scale keeps related surfaces visibly related. Values
/// outside this set should be reserved for one-off geometry such as charts.
enum AppRadius {
    static let compact: CGFloat = 10
    static let control: CGFloat = 12
    static let button: CGFloat = 14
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

/// Crisp tactile spring button style shared with Clarity v2.2 Liquid Glass controls.
struct TactileButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

// MARK: - Liquid Glass Chrome (Clarity v2.2)
//
// Solid surfaces (`bgPrimary` / `bgSecondary`) own nutrition data and numbers
// for maximum legibility. Liquid Glass is reserved for floating chrome: the
// floating tab dock, toasts, header action circles, and tinted primary CTAs.

private struct SpecularGlassRim<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        shape.strokeBorder(
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.28), Color.white.opacity(0.06)]
                    : [Color.white.opacity(0.90), Color.black.opacity(0.08)],
                startPoint: .top,
                endPoint: .bottom
            ),
            lineWidth: 0.75
        )
    }
}

private struct SpecularGlassFill<S: InsettableShape>: View {
    let shape: S
    let tint: Color?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        shape
            .fill(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.white.opacity(0.10), Color.white.opacity(0.05)]
                        : [Color.white.opacity(0.85), Color.black.opacity(0.04)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                if let tint {
                    shape.fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.12))
                }
            }
    }
}

/// Reusable Liquid Glass icon badge (header chevrons, add button, close buttons).
/// Pass `liveGlass: false` inside repeating scroll cells to avoid per-row GPU blur passes.
struct GlassCircleIcon: View {
    let systemName: String
    var tint: Color = Color.textSecondary
    var size: CGFloat = 36
    var iconSize: CGFloat = 15
    var iconWeight: Font.Weight = .semibold
    var glassTint: Color? = nil
    var liveGlass: Bool = true

    var body: some View {
        let base = Image(systemName: systemName)
            .font(.system(size: iconSize, weight: iconWeight))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
        if liveGlass {
            base.liquidGlassInteractive(in: Circle(), tint: glassTint)
        } else {
            base.specularGlassSurface(in: Circle(), tint: glassTint)
        }
    }
}

// MARK: - Card Modifier

/// Standard "premium" card chrome used across the app: 16pt continuous radius,
/// `bgSecondary` fill, and an adaptive `hairline` inset border visible in both
/// light and dark mode.
struct PremiumCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(Color.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .strokeBorder(Color.hairline, lineWidth: 0.5)
                    )
            )
    }
}

// MARK: - Day-change refresh

/// Rebuilds a view's time-sensitive state when the app returns to the
/// foreground or the calendar day rolls over (`significantTimeChangeNotification`).
private struct RefreshesOnDayChange: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { action() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                action()
            }
    }
}

extension View {
    func premiumCard() -> some View {
        modifier(PremiumCard())
    }

    /// `.font(.system(size:weight:design:))` that scales with Dynamic Type.
    func scaledFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .rounded,
        relativeTo textStyle: Font.TextStyle = .body,
        monospacedDigit: Bool = false
    ) -> some View {
        modifier(ScaledSystemFont(
            size: size,
            weight: weight,
            design: design,
            relativeTo: textStyle,
            monospacedDigit: monospacedDigit
        ))
    }

    /// Floating Liquid Glass surface for non-interactive or container chrome
    /// (floating tab dock, toasts, banners).
    @ViewBuilder
    func liquidGlassSurface<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint { shape.fill(tint.opacity(0.14)) }
                        }
                        .shadow(color: Color.black.opacity(0.16), radius: 16, x: 0, y: 6)
                }
                .overlay { SpecularGlassRim(shape: shape).allowsHitTesting(false) }
        }
    }

    /// Interactive Liquid Glass control (floating pills, header icon circles,
    /// neutral sheet buttons).
    @ViewBuilder
    func liquidGlassInteractive<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint).interactive(), in: shape)
            } else {
                self.glassEffect(.regular.interactive(), in: shape)
            }
        } else {
            self
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint { shape.fill(tint.opacity(0.18)) }
                        }
                        .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 4)
                }
                .overlay { SpecularGlassRim(shape: shape).allowsHitTesting(false) }
        }
    }

    /// Zero-backdrop Specular Glass surface for repeating list rows, search bars
    /// and chips: rim-lit Liquid Glass look without per-cell GPU blur passes.
    func specularGlassSurface<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        self
            .background {
                SpecularGlassFill(shape: shape, tint: tint)
            }
            .overlay {
                SpecularGlassRim(shape: shape)
                    .allowsHitTesting(false)
            }
    }

    /// High-contrast tinted Liquid Glass fill for primary CTAs: luminous vertical
    /// gradient + top specular glass rim + subtle elevation with zero offscreen
    /// backdrop-blur overhead.
    func tintedGlassAction(_ tint: Color, cornerRadius: CGFloat = AppRadius.button) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(
                shape
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.96), tint],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.18), Color.clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.42), Color.white.opacity(0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                    )
                    .shadow(color: tint.opacity(0.22), radius: 8, x: 0, y: 3)
            )
    }

    /// Soft edge transition under floating Liquid Glass bars on iOS 26+.
    @ViewBuilder
    func softScrollEdge() -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
    }

    /// Adds a "Fertig" button above `.decimalPad` / `.numberPad` keyboards so
    /// numeric fields can always be dismissed cleanly. Apply ONCE per screen at
    /// container level (never on screens that already define a `.keyboard` toolbar).
    func decimalKeyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil, from: nil, for: nil
                    )
                }
                .font(.appButton)
                .foregroundStyle(Color.seaGlassOnTint)
            }
        }
    }

    /// Runs `action` whenever the app becomes active or the calendar day rolls over.
    func refreshesOnDayChange(_ action: @escaping () -> Void) -> some View {
        modifier(RefreshesOnDayChange(action: action))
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
