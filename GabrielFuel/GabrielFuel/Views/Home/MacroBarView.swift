import SwiftUI

struct MacroBarView: View {
    let entries: [LogEntry]
    let proteinGoal: Double?
    let carbsGoal: Double?
    let fatGoal: Double?

    private var protein: Double { NutritionCalculator.totalProtein(from: entries) }
    private var carbs: Double { NutritionCalculator.totalCarbs(from: entries) }
    private var fat: Double { NutritionCalculator.totalFat(from: entries) }
    private var totalKcal: Double { NutritionCalculator.totalCalories(from: entries) }

    private func energyPct(_ grams: Double, kcalPerGram: Double) -> Double? {
        guard totalKcal > 0 else { return nil }
        return (grams * kcalPerGram / totalKcal) * 100
    }

    var body: some View {
        HStack(spacing: 0) {
            MacroArcItem(
                macro: .protein,
                value: protein,
                goal: proteinGoal,
                energyPct: energyPct(protein, kcalPerGram: 4)
            )

            separator

            MacroArcItem(
                macro: .carbs,
                value: carbs,
                goal: carbsGoal,
                energyPct: energyPct(carbs, kcalPerGram: 4)
            )

            separator

            MacroArcItem(
                macro: .fat,
                value: fat,
                goal: fatGoal,
                energyPct: energyPct(fat, kcalPerGram: 9)
            )
        }
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.themeBorder)
            .frame(width: 0.5, height: 72)
    }
}

struct MacroArcItem: View {
    let macro: Macro
    let value: Double
    let goal: Double?
    let energyPct: Double?

    private let arcDiameter: CGFloat = 76
    private let arcLineWidth: CGFloat = 7

    private var color: Color { macro.pair.fg }

    private var progress: Double {
        guard let g = goal, g > 0 else { return 0 }
        return min(value / g, 1.0)
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                // Background track
                Circle()
                    .stroke(color.opacity(0.13), lineWidth: arcLineWidth)
                    .frame(width: arcDiameter, height: arcDiameter)

                // Progress arc (only rendered when a goal is set)
                if goal != nil {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            color,
                            style: StrokeStyle(lineWidth: arcLineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: arcDiameter, height: arcDiameter)
                        .shadow(color: color.opacity(0.35), radius: 4, x: 0, y: 0)
                        .animation(.easeInOut(duration: 0.5), value: progress)
                }

                // Center: gram value
                VStack(spacing: 1) {
                    Text("\(Int(value))")
                        .font(.appNumericSm)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.25), value: value)
                        .foregroundStyle(color)

                    Text("g")
                        .font(.appPill).tracking(0.4)
                        .foregroundStyle(color.opacity(0.6))
                }
            }

            // Label + energy %
            VStack(spacing: 2) {
                Text(macro.label)
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)

                if let pct = energyPct {
                    Text(String(format: "%.0f%%", pct))
                        .font(.appPill).tracking(0.4)
                        .foregroundStyle(color.opacity(0.85))
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.25), value: pct)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
