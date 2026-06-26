import SwiftUI

/// Proactive one-tap meal-combo card rendered inline in the matching empty meal
/// slot on Home. When `RecipeSuggestionService` detects a recurring same-slot
/// combo for the current time-of-day and that slot is empty today, this surfaces
/// it with a primary "Mit 1 Tap loggen" action (logs every food at the user's
/// last-used portion) and a small ✕ that snoozes it 30 days (shared with the
/// Rezepte suggestions). Pure presentation — the parent owns logging + dismissal.
struct ComboSuggestionCard: View {
    let title: String
    let combo: SuggestedCombo
    /// Pre-summed kcal of the combo at each food's last-used (then default) portion.
    let totalCalories: Double
    let useKJ: Bool
    let onLog: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.seaGlass)
                    Text("VORSCHLAG")
                        .font(.appPill).tracking(1.5)
                        .foregroundStyle(Color.seaGlass)
                }
                Spacer()
                Text("\(combo.count)×")
                    .font(.appNumericSm)
                    .foregroundStyle(Color.seaGlass)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.textTertiary)
                        .frame(width: 26, height: 26)
                        .background(Color.bgTertiary)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Vorschlag ausblenden")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Text(combo.foodNames.joined(separator: " · "))
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(2)
            }

            HStack(spacing: 12) {
                Button(action: onLog) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("Mit 1 Tap loggen")
                            .font(.appBody.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(Color.seaGlass)
                    .clipShape(Capsule())
                    .shadow(color: Color.seaGlass.opacity(0.3), radius: 6, y: 3)
                }
                .buttonStyle(.plain)

                Spacer()

                Text(NutritionCalculator.formatCalories(totalCalories, useKJ: useKJ))
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary.opacity(0.8))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.seaGlass.opacity(0.16), Color.seaGlass.opacity(0.06)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.seaGlass.opacity(0.25), lineWidth: 0.75)
                )
        )
    }
}
