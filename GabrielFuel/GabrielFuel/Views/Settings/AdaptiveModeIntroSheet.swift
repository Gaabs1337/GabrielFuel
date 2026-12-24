import SwiftUI

/// Educational pre-onboarding sheet. Explains what adaptive mode does and what changes
/// for the user, so activation is informed rather than blind. Presented before the actual
/// goal-setup flow (Tier 1 or Tier 2 onboarding) when the user toggles adaptive mode on.
///
/// The "Weiter zum Setup" CTA flips `continueRequested` to `true` and dismisses. The
/// caller observes this in its `.sheet(onDismiss:)` to chain in the next sheet without
/// any DispatchQueue-based timing. (Audit fix M-8.)
struct AdaptiveModeIntroSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var continueRequested: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Hero
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ADAPTIVER MODUS")
                            .font(.appPill).tracking(1.5)
                            .foregroundStyle(Color.seaGlass)
                        Text("So funktioniert's")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                        Text("Dein Kalorienziel passt sich automatisch an, damit du dein Wunsch-Tempo triffst.")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                            .padding(.top, 8)
                    }

                    // What happens
                    sectionHeader("Was passiert")
                    bulletRow(icon: "chart.line.uptrend.xyaxis", color: .seaGlass,
                              title: "Wöchentlicher Check-in",
                              text: "Jeden Sonntag schaue ich auf deinen Trend und schlage ggf. ein neues Kalorienziel vor.")
                    bulletRow(icon: "scalemass.fill", color: .seaGlass,
                              title: "Trend-Gewicht",
                              text: "Tägliche Gewichts-Schwankungen werden geglättet — du siehst die echte Entwicklung statt Wasser-Lärm.")
                    bulletRow(icon: "calendar.badge.clock", color: .seaGlass,
                              title: "Forecast",
                              text: "Auf Home siehst du jederzeit, wann du dein Zielgewicht bei aktuellem Tempo erreichst.")

                    // What you control
                    sectionHeader("Was du behältst")
                    bulletRow(icon: "hand.raised.fill", color: .seaGlass,
                              title: "Volle Kontrolle",
                              text: "Vorschläge sind Empfehlungen — du übernimmst, editierst oder skippst sie.")
                    bulletRow(icon: "shield.fill", color: .seaGlass,
                              title: "Maximal ±\(Energy.text(150)) pro Woche",
                              text: "Anpassungen sind sanft. Keine drastischen Sprünge.")
                    bulletRow(icon: "exclamationmark.triangle.fill", color: .warningRed,
                              title: "Daten-Schutz",
                              text: "Bei zu wenigen Wiegungen oder hoher Schwankung schweige ich. Lieber keine Empfehlung als eine schlechte.")

                    // What needs to be set up
                    sectionHeader("Wofür ich frage")
                    bulletRow(icon: "person.fill", color: .textSecondary,
                              title: "Dein Ziel",
                              text: "Cut, Maintain oder Bulk + gewünschtes Tempo (z.B. -0,5 kg/Woche).")
                    bulletRow(icon: "target", color: .textSecondary,
                              title: "Optional: Wunschgewicht",
                              text: "Nur für die Forecast-Anzeige. Beeinflusst nicht den Algorithmus.")
                    bulletRow(icon: "heart.text.square.fill", color: .healthKitRed,
                              title: "Apple Health-Daten",
                              text: "Falls verfügbar — verbessert die Initial-Schätzung deines Energieumsatzes.")

                    Spacer(minLength: 16)
                }
                .padding()
            }
            .background(Color.bgPrimary)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    // Set the continue-requested flag, then dismiss. The caller's
                    // `.sheet(onDismiss:)` handler reads the flag and chains the next
                    // sheet — no DispatchQueue timing needed. (Audit fix M-8.)
                    continueRequested = true
                    dismiss()
                } label: {
                    Text("Weiter zum Setup")
                        .primaryCTAStyle()
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.appPill).tracking(1.5)
            .foregroundStyle(Color.textSecondary)
            .padding(.top, 8)
    }

    private func bulletRow(icon: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(color)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.appHeadline).foregroundStyle(Color.textPrimary)
                Text(text).font(.appBody).foregroundStyle(Color.textSecondary)
            }
        }
    }
}
