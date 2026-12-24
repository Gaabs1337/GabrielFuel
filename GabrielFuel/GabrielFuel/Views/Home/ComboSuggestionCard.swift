import SwiftUI

/// The single reserved adaptive row on Home. It explains why it appeared and
/// opens the editable composer; it never logs invisibly or moves other sections.
struct ComboSuggestionCard: View {
    let title: String
    let combo: SuggestedCombo
    /// Pre-summed kcal of the combo at each food's last-used (then default) portion.
    let totalCalories: Double
    let useKJ: Bool
    let onSelect: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.sm) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.seaGlass)
                .frame(width: 34, height: 34)
                .background(Color.seaGlass.opacity(0.13), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("PASST JETZT GUT")
                        .font(.appPill)
                        .tracking(1.1)
                        .foregroundStyle(Color.seaGlass)
                    Text("· \(combo.count)× in 14 Tagen")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(1)
                }
                Text(title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text("\(combo.foodNames.joined(separator: " · ")) · \(NutritionCalculator.formatGroupedCalories(totalCalories, useKJ: useKJ))")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            VStack(spacing: 8) {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.textTertiary)
                        .frame(width: 24, height: 24)
                        .minimumTapArea(visualSize: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Vorschlag 30 Tage ausblenden")

                Button(action: onSelect) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.onAccent)
                        .frame(width: 30, height: 30)
                        .background(Color.seaGlass, in: Circle())
                        .minimumTapArea(visualSize: 30)
                }
                .buttonStyle(PremiumPressStyle())
                .accessibilityLabel("Kombination öffnen")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.seaGlass.opacity(0.16), Color.seaGlass.opacity(0.06)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .strokeBorder(Color.seaGlass.opacity(0.25), lineWidth: 0.75)
                )
        )
    }
}
