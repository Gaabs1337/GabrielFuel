import SwiftUI
import SwiftData

/// Celebratory card on Home when the user's trend weight reaches their target.
struct TargetReachedCard: View {
    @Bindable var settings: UserSettings

    var body: some View {
        VStack(spacing: 12) {
            Text("🎯 Zielgewicht erreicht!")
                .font(.title2.bold())
            Text("Möchtest du in den Maintain-Modus wechseln, um dein Gewicht zu halten?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Auf Maintain umstellen") {
                settings.goalMode = .maintain
                settings.weeklyRateKg = 0
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }
}
