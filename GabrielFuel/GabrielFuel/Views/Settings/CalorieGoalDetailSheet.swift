import SwiftUI
import SwiftData

/// Detail sheet for the mutating calorie-goal row in Settings (spec §8.3 Pattern 1).
/// Combines: static/adaptive toggle, current goal display, adaptive parameters,
/// audit-trail link, and re-setup access.
struct CalorieGoalDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    @Query private var weighings: [WeightEntry]
    @Query private var logs: [LogEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    @State private var showOnboarding = false
    @State private var showAdjustmentHistory = false

    /// Tier 1 (≥14d logs + ≥5 weighings) → single-sheet; otherwise → multi-step
    private var useTier1Onboarding: Bool {
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
        let logsIn14d = logs.filter { $0.date >= cutoff14d }
        let logDays = AdaptiveAlgorithmService.uniqueLogDays(logsIn14d)
        return logDays >= 14 && weighings.count >= 5
    }

    /// True when the user has previously completed onboarding — used to skip re-onboarding
    /// on toggle-off-then-on.
    private var hasAdaptiveConfig: Bool {
        settings.goalMode != nil
            && settings.weeklyRateKg != nil
            && settings.tdeeSource != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Modus", selection: Binding(
                        get: { settings.adaptiveModeEnabled ? "adaptive" : "static" },
                        set: { newValue in
                            if newValue == "adaptive" {
                                // If goal already configured (user just toggled off and back on),
                                // re-enable without forcing them through onboarding again.
                                if hasAdaptiveConfig {
                                    settings.adaptiveModeEnabled = true
                                } else {
                                    showOnboarding = true
                                }
                            } else {
                                deactivateAdaptive()
                            }
                        }
                    )) {
                        Text("Statisch").tag("static")
                        Text("Adaptiv").tag("adaptive")
                    }
                    .pickerStyle(.segmented)
                }

                if settings.adaptiveModeEnabled {
                    adaptiveSection
                } else {
                    staticSection
                }
            }
            .navigationTitle("Kalorienziel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .sheet(isPresented: $showOnboarding) {
                if useTier1Onboarding {
                    AdaptiveOnboardingTier1View(settings: settings)
                } else {
                    AdaptiveOnboardingTier2View(settings: settings)
                }
            }
            .sheet(isPresented: $showAdjustmentHistory) {
                AllAdjustmentsView()
            }
        }
    }

    @ViewBuilder
    private var staticSection: some View {
        Section("Tagesziel") {
            HStack {
                Text("Kalorien")
                Spacer()
                TextField("2000", value: Binding(
                    get: { settings.dailyCalorieGoal },
                    set: { settings.dailyCalorieGoal = $0 }
                ), format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                Text("kcal").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var adaptiveSection: some View {
        Section {
            row("Aktuelles Ziel", "\(Int(settings.dailyCalorieGoal)) kcal")
            row("Modus", settings.goalMode?.displayName ?? "—")
            row("Rate", String(format: "%.2f kg/Woche", settings.weeklyRateKg ?? 0))
            row("Zielgewicht", settings.targetWeightKg.map { String(format: "%.1f kg", $0) } ?? "—")
            HStack {
                Text("TDEE-Quelle")
                Spacer()
                Text(settings.tdeeSource?.displayName ?? "—")
                    .foregroundStyle(.secondary)
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            row("Letzter Check-in", lastCheckinText)
            Button(action: { showAdjustmentHistory = true }) {
                HStack {
                    Text("Anpassungsverlauf")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
        }
        Section {
            Button("Setup neu starten") { showOnboarding = true }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }

    private var lastCheckinText: String {
        guard let last = checkins.first else { return "—" }
        let days = Calendar.current.dateComponents([.day], from: last.date, to: Date()).day ?? 0
        if days == 0 { return "heute" }
        if days == 1 { return "gestern" }
        return "vor \(days) Tagen"
    }

    private func deactivateAdaptive() {
        settings.adaptiveModeEnabled = false
        // Restore last static goal if we have it; otherwise keep current adaptive value as static
        if let lastStatic = settings.lastStaticGoal {
            settings.dailyCalorieGoal = lastStatic
        }
        // Clear adaptive state to avoid stale data when re-activating later
        settings.tdeeLastRecalibratedAt = nil
    }
}
