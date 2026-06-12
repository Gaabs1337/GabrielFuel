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
        ZStack {
            // Backdrop disk — gives the ring visual substance even at 0% progress,
            // and visually aligns with the MacroStatStrip card surface below.
            Circle()
                .fill(Color.bgSecondary)

            Circle()
                .stroke(Color.themeBorder, lineWidth: 14)

            Circle()
                .trim(from: 0, to: displayedFraction)
                .stroke(
                    ringGradient,
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            // Bright tip cap riding the head of the progress arc.
            if displayedFraction > 0.02 {
                Circle()
                    .fill(.white.opacity(0.9))
                    .frame(width: 6, height: 6)
                    .offset(y: -(size / 2 - 7))
                    .rotationEffect(.degrees(Double(displayedFraction) * 360))
                    .shadow(color: .white.opacity(0.6), radius: 3)
            }

            Circle()
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)

            VStack(spacing: 2) {
                Text("\(calories)")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                    .contentTransition(.numericText())
                Text("kcal")
                    .font(.appPill).tracking(0.6)
                    .foregroundStyle(Color.textTertiary)
                // Audit fix M-6: don't render "von 0" when no goal is set —
                // the NoGoalBanner above already explains the state.
                if goal > 0 {
                    Text("von \(goal)")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(
            color: ringColor.opacity(0.20 + 0.30 * glowStrength),
            radius: 12 + 8 * glowStrength, x: 0, y: 4
        )
        .animation(.spring(response: 0.65, dampingFraction: 0.82), value: displayedFraction)
        .animation(.easeInOut(duration: 0.3), value: isOverGoal)
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
    }
}

#Preview {
    VStack(spacing: 20) {
        CalorieRingHero(calories: 1200, goal: 2000)
        CalorieRingHero(calories: 2100, goal: 2000)
    }
    .padding()
}
