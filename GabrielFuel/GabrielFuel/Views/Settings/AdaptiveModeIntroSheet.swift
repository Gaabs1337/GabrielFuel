import SwiftUI

/// Educational pre-onboarding sheet. Explains what adaptive mode does and what changes
/// for the user, so activation is informed rather than blind. Presented before the actual
/// goal-setup flow (Tier 1 or Tier 2 onboarding) when the user toggles adaptive mode on.
struct AdaptiveModeIntroSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onContinue: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Hero
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Adaptiver Modus")
                            .font(.largeTitle.bold())
                        Text("Dein Kalorienziel passt sich automatisch an, damit du dein Wunsch-Tempo triffst.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }

                    // What happens
                    sectionHeader("Was passiert")
                    bulletRow(icon: "chart.line.uptrend.xyaxis", color: .blue,
                              title: "Wöchentlicher Check-in",
                              text: "Jeden Sonntag schaue ich auf deinen Trend und schlage ggf. ein neues Kalorienziel vor.")
                    bulletRow(icon: "scalemass.fill", color: .orange,
                              title: "Trend-Gewicht",
                              text: "Tägliche Gewichts-Schwankungen werden geglättet — du siehst die echte Entwicklung statt Wasser-Lärm.")
                    bulletRow(icon: "calendar.badge.clock", color: .green,
                              title: "Forecast",
                              text: "Auf Home siehst du jederzeit, wann du dein Zielgewicht bei aktuellem Tempo erreichst.")

                    // What you control
                    sectionHeader("Was du behältst")
                    bulletRow(icon: "hand.raised.fill", color: .purple,
                              title: "Volle Kontrolle",
                              text: "Vorschläge sind Empfehlungen — du übernimmst, editierst oder skippst sie.")
                    bulletRow(icon: "shield.fill", color: .red,
                              title: "Maximal ±150 kcal pro Woche",
                              text: "Anpassungen sind sanft. Keine drastischen Sprünge.")
                    bulletRow(icon: "exclamationmark.triangle.fill", color: .yellow,
                              title: "Daten-Schutz",
                              text: "Bei zu wenigen Wiegungen oder hoher Schwankung schweige ich. Lieber keine Empfehlung als eine schlechte.")

                    // What needs to be set up
                    sectionHeader("Wofür ich frage")
                    bulletRow(icon: "person.fill", color: .gray,
                              title: "Dein Ziel",
                              text: "Cut, Maintain oder Bulk + gewünschtes Tempo (z.B. -0,5 kg/Woche).")
                    bulletRow(icon: "target", color: .gray,
                              title: "Optional: Wunschgewicht",
                              text: "Nur für die Forecast-Anzeige. Beeinflusst nicht den Algorithmus.")
                    bulletRow(icon: "heart.text.square.fill", color: .gray,
                              title: "Apple Health-Daten",
                              text: "Falls verfügbar — verbessert die Initial-Schätzung deines Energieumsatzes.")

                    Spacer(minLength: 16)
                }
                .padding()
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    dismiss()
                    // Defer onContinue slightly so the dismiss animation completes before
                    // the next sheet starts presenting — avoids visual glitch.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        onContinue()
                    }
                } label: {
                    Text("Weiter zum Setup")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.top, 8)
    }

    private func bulletRow(icon: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
