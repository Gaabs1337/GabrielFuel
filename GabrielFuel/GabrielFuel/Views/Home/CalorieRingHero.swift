import SwiftUI

/// Big calorie ring for the Home hero. The centre shows what is left today,
/// which is the number people act on, with eaten / goal underneath.
struct CalorieRingHero: View {
    let calories: Int
    let goal: Int
    var size: CGFloat = 200
    /// Bumped by Home whenever food is logged on the shown day; the ring gives
    /// a short spring "pop" so the log has a visible moment.
    var logPulse: Int = 0

    /// Drives the ring's first appearance: trim animates 0 → progress with a
    /// spring, so opening the tab "fills" the ring instead of rendering static.
    @State private var appeared = false

    private var progress: Double {
        guard goal > 0 else { return 0 }
        return Double(calories) / Double(goal)
    }

    private var isOverGoal: Bool { progress > 1.0 }
    private var remaining: Int { goal - calories }

    private var ringColor: Color {
        isOverGoal ? Color.warningRed : Color.seaGlassGlow
    }

    /// Angular gradient along the stroke — darker tail into a bright head gives
    /// the ring depth that a flat color lacks. Over-goal switches to a warning ramp.
    private var ringGradient: AngularGradient {
        let colors: [Color] = isOverGoal
            ? [Color.orange.opacity(0.85), Color.warningRed]
            : [Color.seaGlass.opacity(0.5), Color.seaGlassGlow]
        return AngularGradient(
            gradient: Gradient(colors: colors),
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(360 * max(displayedFraction, 0.0001))
        )
    }

    private var displayedFraction: CGFloat {
        appeared ? CGFloat(min(progress, 1.0)) : 0
    }

    var body: some View {
        let ringWidth = size * 0.075
        ZStack {
            // Soft halo behind the track: the "glow" without blurring content.
            Circle()
                .stroke(ringColor.opacity(0.08 * min(Double(displayedFraction) * 4, 1)), lineWidth: ringWidth * 2.2)

            Circle()
                .stroke(Color.themeBorder.opacity(0.55), lineWidth: ringWidth)

            Circle()
                .trim(from: 0, to: displayedFraction)
                .stroke(ringGradient, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: ringColor.opacity(0.55), radius: 10)

            // Bright tip cap riding the head of the progress arc.
            if displayedFraction > 0.02 {
                Circle()
                    .fill(.white.opacity(0.92))
                    .frame(width: ringWidth * 0.4, height: ringWidth * 0.4)
                    .offset(y: -(size / 2))
                    .rotationEffect(.degrees(Double(displayedFraction) * 360))
                    .shadow(color: .white.opacity(0.5), radius: 3)
            }

            VStack(spacing: 2) {
                if goal > 0 {
                    Text(abs(remaining).formatted())
                        .font(.system(size: size * 0.22, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText(value: Double(remaining)))
                    Text(isOverGoal ? "kcal drüber" : "kcal übrig")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(isOverGoal ? Color.warningRed : Color.textSecondary)
                    Text("\(calories.formatted()) / \(goal.formatted())")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                        .padding(.top, 2)
                } else {
                    Text(calories.formatted())
                        .font(.system(size: size * 0.22, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText(value: Double(calories)))
                    Text("kcal heute")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
            }
            // Lives inside a fixed-size ring: grows a little, never wraps.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, ringWidth * 1.6)
        }
        .frame(width: size, height: size)
        .keyframeAnimator(initialValue: 1.0, trigger: logPulse) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            SpringKeyframe(1.045, duration: 0.18, spring: .snappy)
            SpringKeyframe(1.0, duration: 0.5, spring: .bouncy)
        }
        .animation(.spring(response: 0.7, dampingFraction: 0.78), value: displayedFraction)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: calories)
        .animation(.easeInOut(duration: 0.3), value: isOverGoal)
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard goal > 0 else { return "\(calories) Kilokalorien heute" }
        return isOverGoal
            ? "\(abs(remaining)) Kilokalorien über dem Ziel, \(calories) von \(goal)"
            : "Noch \(remaining) Kilokalorien übrig, \(calories) von \(goal)"
    }
}

/// Small macro ring under the hero: grams eaten, with goal progress as the arc.
struct MacroMiniRing: View {
    let macro: Macro
    let grams: Int
    let goal: Double?

    private var fraction: Double {
        guard let goal, goal > 0 else { return 0 }
        return min(Double(grams) / goal, 1)
    }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(macro.pair.bg.opacity(0.16), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(macro.pair.bg, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if let goal, goal > 0, Double(grams) >= goal {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(macro.pair.bg)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 40, height: 40)
            .animation(.spring(response: 0.6, dampingFraction: 0.75), value: fraction)

            Text(goal.map { "\(grams)/\(Int($0)) g" } ?? "\(grams) g")
                .font(.appNumericSm)
                .foregroundStyle(Color.textPrimary)
                .contentTransition(.numericText(value: Double(grams)))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(macro.shortLabel)
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal.map { "\(macro.shortLabel) \(grams) von \(Int($0)) Gramm" } ?? "\(macro.shortLabel) \(grams) Gramm")
    }
}

/// Home hero: one big glowing ring for the day, macro mini-rings below,
/// the logging streak, and a single "close the macro gap" action.
struct PremiumDayHero: View {
    let calories: Int
    let goal: Int
    let proteinG: Int
    let carbsG: Int
    let fatG: Int
    let proteinGoal: Double?
    let carbsGoal: Double?
    let fatGoal: Double?
    /// Consecutive logged days ending today (or yesterday if today is empty).
    var streak: Int = 0
    var logPulse: Int = 0
    var onCloseMacroGap: ((Macro) -> Void)? = nil

    /// One action keeps the hero calm. We lead with the least-complete configured
    /// macro instead of rendering three competing CTAs.
    private var primaryGap: (macro: Macro, grams: Double)? {
        let candidates: [(Macro, Double, Double?)] = [
            (.protein, Double(proteinG), proteinGoal),
            (.carbs, Double(carbsG), carbsGoal),
            (.fat, Double(fatG), fatGoal)
        ]
        return candidates.compactMap { macro, value, goal -> (Macro, Double, Double)? in
            guard let goal, goal > 0 else { return nil }
            let gap = max(0, goal - value)
            guard gap >= 1 else { return nil }
            return (macro, gap, value / goal)
        }
        .min { lhs, rhs in
            if lhs.2 != rhs.2 { return lhs.2 < rhs.2 }
            return Macro.allCases.firstIndex(of: lhs.0)! < Macro.allCases.firstIndex(of: rhs.0)!
        }
        .map { ($0.0, $0.1) }
    }

    var body: some View {
        VStack(spacing: 18) {
            CalorieRingHero(calories: calories, goal: goal, size: 196, logPulse: logPulse)
                .padding(.top, 6)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topTrailing) {
                    if streak >= 2 {
                        StreakChip(days: streak)
                    }
                }

            HStack(spacing: 8) {
                MacroMiniRing(macro: .protein, grams: proteinG, goal: proteinGoal)
                MacroMiniRing(macro: .carbs, grams: carbsG, goal: carbsGoal)
                MacroMiniRing(macro: .fat, grams: fatG, goal: fatGoal)
            }

            if let primaryGap, let onCloseMacroGap {
                Button {
                    onCloseMacroGap(primaryGap.macro)
                } label: {
                    let gapText = Text("\(Int(primaryGap.grams.rounded())) g \(primaryGap.macro.shortLabel) offen")
                        .font(.appCaption.weight(.semibold))
                    let arrow = Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                    // With large text the gap wins the space; the arrow alone still
                    // reads as "more" and the button keeps its accessibility hint.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            gapText.lineLimit(1)
                            Spacer(minLength: 8)
                            Text("Vorschläge")
                                .font(.appCaption.weight(.bold))
                                .lineLimit(1)
                            arrow
                        }
                        HStack(spacing: 6) {
                            gapText.lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 8)
                            arrow
                        }
                    }
                    .foregroundStyle(Color.seaGlass)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(Color.seaGlass.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PremiumPressStyle())
                .accessibilityHint("Zeigt passende Lebensmittel und Portionen")
                .accessibilityIdentifier("home.macroGap")
            }
        }
        .padding(AppSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [Color.seaGlass.opacity(0.10), Color.bgSecondary.opacity(0)],
                        center: UnitPoint(x: 0.5, y: 0.32),
                        startRadius: 10,
                        endRadius: 220
                    )
                )
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                        .fill(Color.bgSecondary)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.28), lineWidth: 0.5)
                )
        )
        .accessibilityElement(children: .contain)
    }
}

/// "🔥 12" chip: consecutive logged days.
struct StreakChip: View {
    let days: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill")
                .font(.system(size: 11, weight: .bold))
                .symbolRenderingMode(.multicolor)
            Text("\(days)")
                .font(.appNumericSm)
                .foregroundStyle(Color.textPrimary)
                .contentTransition(.numericText(value: Double(days)))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.orange.opacity(0.14)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days) Tage in Folge geloggt")
    }
}

#Preview {
    PremiumDayHero(
        calories: 1561, goal: 2200,
        proteinG: 139, carbsG: 132, fatG: 53,
        proteinGoal: 160, carbsGoal: 230, fatGoal: 70,
        streak: 12,
        onCloseMacroGap: { _ in }
    )
    .padding()
}
