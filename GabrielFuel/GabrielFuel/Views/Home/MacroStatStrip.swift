import SwiftUI

struct MacroStatStrip: View {
    let proteinG: Int
    let carbsG: Int
    let fatG: Int
    let proteinGoal: Double?
    let carbsGoal: Double?
    let fatGoal: Double?

    var body: some View {
        HStack(spacing: 0) {
            cell(macro: .protein, value: proteinG, goal: proteinGoal)
            divider
            cell(macro: .carbs,   value: carbsG,   goal: carbsGoal)
            divider
            cell(macro: .fat,     value: fatG,     goal: fatGoal)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
    }

    private func cell(macro: Macro, value: Int, goal: Double?) -> some View {
        VStack(spacing: 6) {
            Text("\(value)g")
                .font(.appNumericLg)
                .foregroundStyle(macro.pair.fg)
                .contentTransition(.numericText())

            Text(macro.shortLabel.uppercased())
                .font(.appPill).tracking(0.6)
                .foregroundStyle(Color.textTertiary)

            if let g = goal, g > 0 {
                MacroGoalBar(value: Double(value), goal: g, color: macro.pair.fg)
                    .padding(.horizontal, 6)
                Text("von \(Int(g)) g")
                    .font(.appPill).tracking(0.4)
                    .foregroundStyle(Color.textTertiary)
                    .contentTransition(.numericText())
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.themeBorder)
            .frame(width: 0.5, height: 60)
    }
}

/// Thin horizontal progress bar — fills the macro tint up to its goal and switches
/// to warningRed past 110% to flag overshoot. Sits inside the MacroStatStrip cells.
private struct MacroGoalBar: View {
    let value: Double
    let goal: Double
    let color: Color

    private var progress: Double {
        min(value / goal, 1.0)
    }

    private var overshot: Bool {
        value > goal * 1.10
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(color.opacity(0.13))
                Capsule()
                    .fill(overshot ? Color.warningRed : color)
                    .frame(width: max(2, geo.size.width * progress))
                    .animation(.easeOut(duration: 0.35), value: progress)
            }
        }
        .frame(height: 4)
    }
}

#Preview {
    VStack(spacing: 24) {
        MacroStatStrip(proteinG: 120, carbsG: 240, fatG: 65,
                       proteinGoal: 160, carbsGoal: 300, fatGoal: 80)
            .padding()
        MacroStatStrip(proteinG: 120, carbsG: 240, fatG: 65,
                       proteinGoal: nil, carbsGoal: nil, fatGoal: nil)
            .padding()
    }
}
