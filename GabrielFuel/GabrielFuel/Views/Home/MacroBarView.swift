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
                label: "Protein",
                value: protein,
                goal: proteinGoal,
                energyPct: energyPct(protein, kcalPerGram: 4),
                color: Color(hex: "#4A90D9")
            )

            separator

            MacroArcItem(
                label: "Kohlenhydrate",
                value: carbs,
                goal: carbsGoal,
                energyPct: energyPct(carbs, kcalPerGram: 4),
                color: Color(hex: "#F5A623")
            )

            separator

            MacroArcItem(
                label: "Fett",
                value: fat,
                goal: fatGoal,
                energyPct: energyPct(fat, kcalPerGram: 9),
                color: Color(hex: "#D0021B")
            )
        }
        .padding(.vertical, 16)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1, height: 72)
    }
}

struct MacroArcItem: View {
    let label: String
    let value: Double
    let goal: Double?
    let energyPct: Double?
    let color: Color

    private let arcDiameter: CGFloat = 76
    private let arcLineWidth: CGFloat = 7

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
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.25), value: value)
                        .foregroundStyle(color)

                    Text("g")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(color.opacity(0.6))
                }
            }

            // Label + energy %
            VStack(spacing: 2) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let pct = energyPct {
                    Text(String(format: "%.0f%%", pct))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(color.opacity(0.85))
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.25), value: pct)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r, g, b: Double
        switch hex.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255
            g = Double((int >> 8) & 0xFF) / 255
            b = Double(int & 0xFF) / 255
        default:
            r = 1; g = 1; b = 1
        }
        self.init(red: r, green: g, blue: b)
    }
}
