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
    @State private var showIntroSheet = false
    @State private var introContinueRequested = false
    @State private var showAdjustmentHistory = false

    /// Tier 1 (≥7 log days in the last 14d + ≥5 weighings) → single-sheet onboarding;
    /// otherwise → multi-step. The 7-day threshold means "at least half-active user" —
    /// strict enough that initial TDEE estimate is reasonable, lax enough that real users
    /// who skip a few days don't get bumped to demographics-asking flow.
    private var useTier1Onboarding: Bool {
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date()) ?? Date()
        let logsIn14d = logs.filter { $0.date >= cutoff14d }
        let logDays = AdaptiveAlgorithmService.uniqueLogDays(logsIn14d)
        return logDays >= 7 && weighings.count >= 5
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
                // Hero header
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kalorienziel")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                        Text("Statisch festlegen oder adaptiv anpassen")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 16)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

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
                                    // First-time activation: show intro/explainer FIRST,
                                    // then onboarding. Avoids dropping user into Setup blind.
                                    showIntroSheet = true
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
            .tint(Color.seaGlass)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            // Audit fix M-8: chain intro -> onboarding via onDismiss instead of asyncAfter.
            .sheet(isPresented: $showIntroSheet, onDismiss: {
                if introContinueRequested {
                    introContinueRequested = false
                    showOnboarding = true
                }
            }) {
                AdaptiveModeIntroSheet(continueRequested: $introContinueRequested)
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
        Section {
            HStack {
                Text("Kalorien")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                TextField("2000", value: Binding(
                    get: { settings.dailyCalorieGoal },
                    // Value-format fields commit on submit, so flooring here
                    // doesn't fight the user mid-typing.
                    set: { settings.dailyCalorieGoal = AdaptiveAlgorithmService.flooredManualTarget($0) }
                ), format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                Text("kcal")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            }
        } header: {
            Text("Tagesziel")
        } footer: {
            Text("Mindestens 1.200 kcal.")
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
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text(settings.tdeeSource?.displayName ?? "—")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                Image(systemName: "info.circle")
                    .foregroundStyle(Color.textSecondary)
            }
        }
        Section {
            row("Letzter Check-in", lastCheckinText)
            Button(action: { showAdjustmentHistory = true }) {
                HStack {
                    Text("Anpassungsverlauf")
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .foregroundStyle(Color.textPrimary)
        }
        Section {
            Button("Setup neu starten") { showOnboarding = true }
                .font(.appHeadline)
                .foregroundStyle(Color.seaGlass)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)
            Spacer()
            Text(value)
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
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
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.flooredManualTarget(lastStatic)
        }
        // Clear adaptive state to avoid stale data when re-activating later
        settings.tdeeLastRecalibratedAt = nil
        // Re-apply the notification schedule: the repeating Sunday check-in is
        // gated on adaptiveModeEnabled, but only at (re)scheduling time — without
        // this it keeps firing until the next cold launch rebuilds the schedule.
        let wantsLogging = settings.wantsLoggingReminder
        let loggingHour = settings.loggingReminderHour
        let wantsCheckin = settings.wantsCheckinReminder
        Task {
            await NotificationScheduler.applyCurrentSettings(
                wantsLoggingReminder: wantsLogging,
                loggingHour: loggingHour,
                wantsCheckinReminder: wantsCheckin,
                adaptiveModeEnabled: false
            )
        }
    }
}
