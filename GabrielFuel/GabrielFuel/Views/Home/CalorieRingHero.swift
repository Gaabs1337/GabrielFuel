import SwiftUI

struct CalorieRingHero: View {
    let calories: Int
    let goal: Int
    var size: CGFloat = 140

    /// Drives the ring's first appearance: trim animates 0 → progress with a
    /// spring, so opening the tab "fills" the ring instead of rendering static.
    @State private var appeared = false

    private var progress: Double {
        guard goal > 0 else { return 0 }
        return Double(calories) / Double(goal)
    }

    private var isOverGoal: Bool { progress > 1.0 }

    private var ringColor: Color {
        isOverGoal ? Color.warningRed : Color.seaGlass
    }

    /// Angular gradient along the stroke — darker tail into a bright head gives
    /// the ring depth that a flat color lacks. Over-goal switches to a warning ramp.
    private var ringGradient: AngularGradient {
        let colors: [Color] = isOverGoal
            ? [Color.orange.opacity(0.85), Color.warningRed]
            : [Color.seaGlass.opacity(0.45), Color.seaGlass]
        return AngularGradient(
            gradient: Gradient(colors: colors),
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(360 * max(displayedFraction, 0.0001))
        )
    }

    private var clampedFraction: CGFloat {
        CGFloat(min(progress, 1.0))
    }

    private var displayedFraction: CGFloat {
        appeared ? clampedFraction : 0
    }

    /// 0…1 ramp starting at 80% progress — the glow builds as the goal nears,
    /// turning the shadow from ambience into a quiet celebration.
    private var glowStrength: Double {
        max(0, min(1, (progress - 0.8) / 0.2))
    }

    var body: some View {
        let ringWidth = max(9, size * 0.095)
        ZStack {
            Circle()
                .fill(Color.bgPrimary.opacity(0.82))

            Circle()
                .stroke(Color.themeBorder.opacity(0.58), lineWidth: ringWidth)

            Circle()
                .trim(from: 0, to: displayedFraction)
                .stroke(
                    ringGradient,
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            // Bright tip cap riding the head of the progress arc.
            if displayedFraction > 0.02 {
                Circle()
                    .fill(.white.opacity(0.9))
                    .frame(width: 5, height: 5)
                    .offset(y: -(size / 2 - ringWidth / 2))
                    .rotationEffect(.degrees(Double(displayedFraction) * 360))
                    .shadow(color: .white.opacity(0.45), radius: 2)
            }

            Circle()
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)

            VStack(spacing: 1) {
                Text(goal > 0 ? "\(Int((progress * 100).rounded()))%" : "—")
                    .font(.system(size: size * 0.23, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.textPrimary)
                    .contentTransition(.numericText())
                if goal > 0 {
                    Text(isOverGoal ? "über Ziel" : "verbraucht")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                        // Lives inside a fixed-size ring: grows a little, never wraps.
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(
            color: ringColor.opacity(0.12 + 0.18 * glowStrength),
            radius: 8 + 5 * glowStrength, x: 0, y: 3
        )
        .animation(.spring(response: 0.65, dampingFraction: 0.82), value: displayedFraction)
        .animation(.easeInOut(duration: 0.3), value: isOverGoal)
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
    }
}

/// Direction "Sculpted Progress": keeps GabrielFuel's recognisable ring but
/// turns the former ring + separate macro slab into one composed premium object.
/// The result is calmer, denser, and puts the actionable remaining budget first.
struct SculptedDailySummary: View {
    let calories: Int
    let goal: Int
    let proteinG: Int
    let carbsG: Int
    let fatG: Int
    let proteinGoal: Double?
    let carbsGoal: Double?
    let fatGoal: Double?
    var onCloseMacroGap: ((Macro) -> Void)? = nil

    private var remaining: Int { max(0, goal - calories) }
    private var isOver: Bool { goal > 0 && calories > goal }

    /// One action keeps the hero calm. We lead with the least-complete configured
    /// macro instead of rendering three competing CTAs beside the three bars.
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
        VStack(spacing: 13) {
            HStack(spacing: AppSpacing.md) {
                CalorieRingHero(calories: calories, goal: goal, size: 96)

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(isOver ? "Über dem Ziel" : "Noch verfügbar")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(isOver ? Color.warningRed : Color.seaGlass)
                        Text(goal > 0 ? "\(isOver ? calories - goal : remaining) kcal" : "Kein Ziel")
                            .font(.appNumericLg)
                            .foregroundStyle(Color.textPrimary)
                            .contentTransition(.numericText())
                        if goal > 0 {
                            Text("\(calories.formatted()) von \(goal.formatted()) kcal")
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }

                    VStack(spacing: 6) {
                        compactMacro(.protein, value: proteinG, goal: proteinGoal)
                        compactMacro(.carbs, value: carbsG, goal: carbsGoal)
                        compactMacro(.fat, value: fatG, goal: fatGoal)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
                    // Grows with large text instead of clipping it.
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
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.28), lineWidth: 0.5)
                )
        )
        .shadow(color: Color.textPrimary.opacity(0.035), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
    }

    private func compactMacro(_ macro: Macro, value: Int, goal: Double?) -> some View {
        VStack(spacing: 3) {
            HStack {
                Text(macro.shortLabel)
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                Spacer()
                Text(goal.map { "\(value) / \(Int($0)) g" } ?? "\(value) g")
                    .font(.appNumericSm)
                    .foregroundStyle(macro.pair.fg)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(macro.pair.bg.opacity(0.13))
                    Capsule()
                        .fill(macro.pair.bg)
                        .frame(
                            width: goal.map { max(2, geometry.size.width * min(Double(value) / max($0, 1), 1)) }
                                ?? max(2, geometry.size.width * min(Double(value) / 150, 1))
                        )
                }
            }
            .frame(height: 3)
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        CalorieRingHero(calories: 1200, goal: 2000)
        CalorieRingHero(calories: 2100, goal: 2000)
    }
    .padding()
}
