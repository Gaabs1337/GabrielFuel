import SwiftUI

/// Big calorie ring for the Home hero. The centre shows what is left today,
/// which is the number people act on, with eaten / goal underneath.
struct CalorieRingHero: View {
    let calories: Int
    let goal: Int
    var useKJ: Bool = false
    var size: CGFloat = 200
    /// Bumped by Home whenever food is logged on the shown day; the ring gives
    /// a short spring "pop" so the log has a visible moment.
    var logPulse: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Drives the ring's first appearance: trim animates 0 → progress with a
    /// spring, so opening the tab "fills" the ring instead of rendering static.
    @State private var appeared = false

    private var progress: Double {
        guard goal > 0 else { return 0 }
        return Double(calories) / Double(goal)
    }

    private var isOverGoal: Bool { progress > 1.0 }
    private var remaining: Int { goal - calories }
    private var displayCalories: Int { NutritionCalculator.displayEnergy(Double(calories), useKJ: useKJ) }
    private var displayGoal: Int { NutritionCalculator.displayEnergy(Double(goal), useKJ: useKJ) }
    private var displayRemaining: Int { displayGoal - displayCalories }
    private var unit: String { NutritionCalculator.energyUnit(useKJ: useKJ) }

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
                    Text(abs(displayRemaining).formatted())
                        .font(.system(size: size * 0.22, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText(value: Double(displayRemaining)))
                    Text(isOverGoal ? "\(unit) drüber" : "\(unit) übrig")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(isOverGoal ? Color.warningRed : Color.textSecondary)
                    Text("\(displayCalories.formatted()) / \(displayGoal.formatted())")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                        .padding(.top, 2)
                } else {
                    Text(displayCalories.formatted())
                        .font(.system(size: size * 0.22, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText(value: Double(displayCalories)))
                    Text("\(unit) heute")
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
        .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : logPulse) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            SpringKeyframe(1.045, duration: 0.18, spring: .snappy)
            SpringKeyframe(1.0, duration: 0.5, spring: .bouncy)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.78), value: displayedFraction)
        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: calories)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: isOverGoal)
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("home.calorieRing")
    }

    private var accessibilityText: String {
        let spoken = NutritionCalculator.spokenEnergyUnit(useKJ: useKJ)
        guard goal > 0 else { return "\(displayCalories) \(spoken) heute" }
        return isOverGoal
            ? "\(abs(displayRemaining)) \(spoken) über dem Ziel, \(displayCalories) von \(displayGoal)"
            : "Noch \(displayRemaining) \(spoken) übrig, \(displayCalories) von \(displayGoal)"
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
    var useKJ: Bool = false
    /// Consecutive logged days ending today (or yesterday if today is empty).
    var streak: Int = 0
    var logPulse: Int = 0
    var onCloseMacroGap: ((Macro) -> Void)? = nil

    /// Goals already celebrated (or already met when the view appeared), so a
    /// burst only fires when a log pushes a goal over the line.
    @State private var celebratedGoals: Set<DayGoal>? = nil
    @State private var celebration: DayGoal? = nil
    @State private var burstTrigger = 0

    private var metGoals: Set<DayGoal> {
        var met = Set<DayGoal>()
        if DayGoalWindow.contains(kcal: Double(calories), goal: Double(goal)) { met.insert(.calories) }
        if let proteinGoal, proteinGoal > 0, Double(proteinG) >= proteinGoal { met.insert(.protein) }
        if let carbsGoal, carbsGoal > 0, Double(carbsG) >= carbsGoal { met.insert(.carbs) }
        if let fatGoal, fatGoal > 0, Double(fatG) >= fatGoal { met.insert(.fat) }
        return met
    }

    private func celebrateNewGoals() {
        let met = metGoals
        let previous = celebratedGoals ?? met
        celebratedGoals = met
        // Calories first: it is the headline goal.
        guard let newest = DayGoal.allCases.first(where: { met.contains($0) && !previous.contains($0) }) else { return }
        burstTrigger += 1
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { celebration = newest }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            withAnimation(.easeOut(duration: 0.3)) {
                if celebration == newest { celebration = nil }
            }
        }
    }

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
            CalorieRingHero(calories: calories, goal: goal, useKJ: useKJ, size: 196, logPulse: logPulse)
                .padding(.top, 6)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topTrailing) {
                    if streak >= 2 {
                        StreakChip(days: streak)
                    }
                }
                .overlay {
                    CelebrationBurst(trigger: burstTrigger, radius: 128)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .bottom) {
                    if let celebration {
                        GoalReachedBanner(goal: celebration)
                            .offset(y: 14)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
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
        .onAppear { if celebratedGoals == nil { celebratedGoals = metGoals } }
        .onChange(of: logPulse) { celebrateNewGoals() }
        .onChange(of: metGoals) { _, met in
            // Undo, delete or a day switch: forget goals that are no longer met,
            // so reaching them again celebrates again.
            if let celebrated = celebratedGoals { celebratedGoals = celebrated.intersection(met) }
        }
        .sensoryFeedback(.success, trigger: burstTrigger)
    }
}

/// A daily goal the hero can celebrate.
enum DayGoal: CaseIterable, Hashable {
    case calories, protein, carbs, fat

    var title: String {
        switch self {
        case .calories: return "Kalorienziel erreicht"
        case .protein: return "Proteinziel erreicht"
        case .carbs: return "Carbs-Ziel erreicht"
        case .fat: return "Fettziel erreicht"
        }
    }

    var emoji: String {
        switch self {
        case .calories: return "🎯"
        case .protein: return "💪"
        case .carbs: return "⚡️"
        case .fat: return "🥑"
        }
    }

    var tint: Color {
        switch self {
        case .calories: return .seaGlass
        case .protein: return Macro.protein.pair.bg
        case .carbs: return Macro.carbs.pair.bg
        case .fat: return Macro.fat.pair.bg
        }
    }
}

/// Glowing pill that pops under the ring when a goal is reached.
struct GoalReachedBanner: View {
    let goal: DayGoal

    var body: some View {
        HStack(spacing: 6) {
            Text(goal.emoji)
            Text(goal.title)
                .font(.appCaption.weight(.bold))
                .foregroundStyle(Color.textPrimary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule().fill(Color.bgTertiary)
                .overlay(Capsule().strokeBorder(goal.tint.opacity(0.7), lineWidth: 1))
                .shadow(color: goal.tint.opacity(0.45), radius: 12)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.goalReached")
    }
}

/// Confetti-like burst of dots flying out of the ring centre.
struct CelebrationBurst: View {
    let trigger: Int
    var radius: CGFloat = 120

    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let colors: [Color] = [
        .seaGlass, Macro.protein.pair.bg, Macro.carbs.pair.bg, Macro.fat.pair.bg, .white
    ]
    private static let count = 22

    var body: some View {
        ZStack {
            ForEach(0..<Self.count, id: \.self) { index in
                let angle = Double(index) / Double(Self.count) * 2 * .pi + Double(index % 3) * 0.17
                let distance = radius * (0.72 + CGFloat(index % 4) * 0.1)
                let size: CGFloat = index % 3 == 0 ? 8 : 5
                Group {
                    if index % 5 == 0 {
                        RoundedRectangle(cornerRadius: 1.5).frame(width: size * 1.6, height: size * 0.7)
                    } else {
                        Circle().frame(width: size, height: size)
                    }
                }
                .foregroundStyle(Self.colors[index % Self.colors.count])
                .rotationEffect(.degrees(Double(progress) * 220 * (index.isMultiple(of: 2) ? 1 : -1)))
                .offset(
                    x: cos(angle) * distance * progress,
                    y: sin(angle) * distance * progress + 30 * progress * progress
                )
                .scaleEffect(1 - progress * 0.4)
                .opacity(progress == 0 ? 0 : Double(1 - progress))
            }
        }
        .onChange(of: trigger) {
            guard !reduceMotion else { return }
            progress = 0
            // Reset first, animate on the next run loop so a repeat burst replays.
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 1.1)) { progress = 1 }
            }
        }
        .accessibilityHidden(true)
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
