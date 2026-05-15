import SwiftUI

/// Capsule chip labelling a `Macro` (Protein / Carbs / Fett) with optional inline value.
/// Shares chrome with `MealPill`; colours come from `MacroPalette` so chips match the
/// macro-bar segments, edit-sheet accents, and Macro-Trend chart lines.
struct MacroPill: View {
    let macro: Macro
    let value: String?  // optional inline value, e.g. "32g"
    var compact: Bool = false

    init(macro: Macro, value: String? = nil, compact: Bool = false) {
        self.macro = macro
        self.value = value
        self.compact = compact
    }

    var body: some View {
        let pair = macro.pair
        HStack(spacing: 6) {
            Text(macro.shortLabel.uppercased())
                .font(.appPill).tracking(compact ? 0.4 : 0.6)
            if let value {
                Text(value).font(.appNumericSm)
            }
        }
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
        ForEach(Macro.allCases, id: \.self) { MacroPill(macro: $0) }
        ForEach(Macro.allCases, id: \.self) { MacroPill(macro: $0, value: "32g") }
    }
    .padding()
    .background(Color.bgPrimary)
}
