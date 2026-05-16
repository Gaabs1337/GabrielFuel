import SwiftUI

struct CalorieRingHero: View {
    let calories: Int
    let goal: Int
    var size: CGFloat = 140

    private var progress: Double {
        guard goal > 0 else { return 0 }
        return Double(calories) / Double(goal)
    }

    private var isOverGoal: Bool { progress > 1.0 }

    private var ringColor: Color {
        isOverGoal ? Color.warningRed : Color.seaGlass
    }

    private var clampedFraction: CGFloat {
        CGFloat(min(progress, 1.0))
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
                .trim(from: 0, to: clampedFraction)
                .stroke(
                    ringColor,
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.4), value: clampedFraction)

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
            color: ringColor.opacity(0.20),
            radius: 12, x: 0, y: 4
        )
    }
}

#Preview {
    VStack(spacing: 20) {
        CalorieRingHero(calories: 1200, goal: 2000)
        CalorieRingHero(calories: 2100, goal: 2000)
    }
    .padding()
}
