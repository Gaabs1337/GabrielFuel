import SwiftUI

struct MacroStatStrip: View {
    let proteinG: Int
    let carbsG: Int
    let fatG: Int

    var body: some View {
        HStack(spacing: 0) {
            cell(macro: .protein, value: proteinG)
            divider
            cell(macro: .carbs,   value: carbsG)
            divider
            cell(macro: .fat,     value: fatG)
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

    private func cell(macro: Macro, value: Int) -> some View {
        VStack(spacing: 6) {
            Text("\(value)g")
                .font(.appNumericLg)
                .foregroundStyle(macro.pair.fg)
                .contentTransition(.numericText())
            Text(macro.shortLabel.uppercased())
                .font(.appPill).tracking(0.6)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.themeBorder)
            .frame(width: 0.5, height: 32)
    }
}

#Preview {
    MacroStatStrip(proteinG: 120, carbsG: 240, fatG: 65)
        .padding()
}
