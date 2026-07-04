import SwiftUI

/// Capsule chip labelling a `MealType` (Frühstück / Mittagessen / Abendessen / Snacks).
/// Mirrors GabrielLift's `MusclePill` chrome but pulls colours from `MealPalette` so
/// pills stay in sync with `MealSlotView` tints and day-segment breakdowns.
struct MealPill: View {
    let meal: MealType
    var compact: Bool = false

    var body: some View {
        let pair = meal.pair
        Text(meal.rawValue.uppercased())
            .font(.appPill)
            .tracking(compact ? 0.4 : 0.8)
            // Never wrap ("MITTAGESSE\nN" in the slot headers): stay on one
            // line, shrink slightly if the header row gets crowded instead.
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(pair.fg)
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 4 : 6)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [pair.bg.opacity(0.20), pair.bg.opacity(0.10)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
    }
}

#Preview {
    VStack(spacing: 8) {
        ForEach(MealType.allCases, id: \.self) { MealPill(meal: $0) }
        ForEach(MealType.allCases, id: \.self) { MealPill(meal: $0, compact: true) }
    }
    .padding()
    .background(Color.bgPrimary)
}
