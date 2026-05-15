import SwiftUI
import SwiftData

/// Celebratory card on Home when the user's trend weight reaches their target.
struct TargetReachedCard: View {
    @Bindable var settings: UserSettings

    var body: some View {
        VStack(spacing: 12) {
            Text("🎯 Zielgewicht erreicht!")
                .font(.appTitle)
                .foregroundStyle(Color.textPrimary)
            Text("Möchtest du in den Maintain-Modus wechseln, um dein Gewicht zu halten?")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
            Button("Auf Maintain umstellen") {
                settings.goalMode = .maintain
                settings.weeklyRateKg = 0
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.seaGlass)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
    }
}
