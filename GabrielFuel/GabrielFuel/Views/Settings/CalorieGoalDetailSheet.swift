import SwiftUI
import SwiftData

/// Detail sheet for the mutating calorie-goal row in Settings (spec §8.3 Pattern 1).
/// Combines: static/adaptive toggle, current goal display, adaptive parameters,
/// audit-trail link, and re-setup access.
struct CalorieGoalDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: UserSettings
    @Query private var weighings: [WeightEntry]
    @Query private var logs: [LogEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    @State private var showOnboarding = false
    @State private var showIntroSheet = false
    @State private var introContinueRequested = false
    @State private var showAdjustmentHistory = false
    /// The field reports every keystroke. Applying the minimum right away turned a
    /// half-deleted number into 1200, so the goal is only set once typing is done.
    @State private var typedGoal: Double?
    @FocusState private var goalFocused: Bool

    init(settings: UserSettings) {
        self.settings = settings
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _logs = Query(filter: #Predicate<LogEntry> { $0.date >= cutoff })
    }

    /// Tier 1 requires that `AdaptiveOnboardingTier1View` can actually compute a
    /// real 14-day user-data TDEE (14-day weight trend + ≥8 complete log days).
    /// Otherwise route straight to Tier 2 (HealthKit / Steps / Mifflin) so
    /// `initialTDEE` is never left `nil`.
    private var useTier1Onboarding: Bool {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let cutoff14d = cal.date(byAdding: .day, value: -13, to: today) ?? today
        let logsIn14d = logs.filter { $0.date >= cutoff14d }
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        guard let change14d = TrendWeightCalculator.trendChange(overDays: 14, in: trendPoints) else {
            return false
        }
        return AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logsIn14d,
            trendChange14d: change14d,
            referenceTarget: settings.dailyCalorieGoal
        ) != nil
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
                            commitTypedGoal()
                            if newValue == "adaptive" {
                                // If goal already configured (user just toggled off and back on),
                                // re-enable without forcing them through onboarding again.
                                if hasAdaptiveConfig {
                                    reactivateAdaptive()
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
            .themedForm()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .decimalKeyboardDoneButton()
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
            .onDisappear(perform: commitTypedGoal)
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
                TextField(Energy.number(2000), value: Energy.field(Binding(
                    get: { typedGoal ?? settings.dailyCalorieGoal },
                    set: { typedGoal = $0 }
                )), format: .number)
                .focused($goalFocused)
                .onChange(of: goalFocused) { _, focused in if !focused { commitTypedGoal() } }
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 80)
                .accessibilityIdentifier("goal.kcal")
                Text(Energy.unit)
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            }
        } header: {
            Text("Tagesziel")
        } footer: {
            Text("Mindestens \(Energy.text(AdaptiveAlgorithmService.minimumCalorieTarget)).")
        }
    }

    @ViewBuilder
    private var adaptiveSection: some View {
        Section {
            row("Aktuelles Ziel", NutritionCalculator.formatGroupedCalories(settings.dailyCalorieGoal, useKJ: settings.useKilojoules))
            row("Modus", settings.goalMode?.displayName ?? "—")
            row("Rate", String(german: "%.2f kg/Woche", settings.weeklyRateKg ?? 0))
            row("Zielgewicht", settings.targetWeightKg.map { String(german: "%.1f kg", $0) } ?? "—")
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

    private func commitTypedGoal() {
        guard let typed = typedGoal else { return }
        typedGoal = nil
        settings.dailyCalorieGoal = Energy.useKJ
            // Whole kcal would turn a typed 8400 kJ into 8401.
            ? max(AdaptiveAlgorithmService.minimumCalorieTarget, typed)
            : AdaptiveAlgorithmService.flooredManualTarget(typed)
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings)
    }

    private func reactivateAdaptive() {
        // Switching back to "Statisch" restores this; without it an older goal returned.
        settings.lastStaticGoal = settings.dailyCalorieGoal
        settings.adaptiveModeEnabled = true
        if let tdee = checkins.first(where: { $0.tdeeEstimate != nil })?.tdeeEstimate ?? settings.initialTDEE,
           let rate = settings.weeklyRateKg {
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.initialTarget(
                tdee: tdee,
                goalRateKgPerWeek: rate
            )
        }
        settings.tdeeLastRecalibratedAt = Date()
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings)
        let wantsLogging = settings.wantsLoggingReminder
        let loggingHour = settings.loggingReminderHour
        let wantsCheckin = settings.wantsCheckinReminder
        Task {
            await NotificationScheduler.applyCurrentSettings(
                wantsLoggingReminder: wantsLogging,
                loggingHour: loggingHour,
                wantsCheckinReminder: wantsCheckin,
                adaptiveModeEnabled: true
            )
        }
    }

    private func deactivateAdaptive() {
        settings.adaptiveModeEnabled = false
        // Restore last static goal if we have it; otherwise keep current adaptive value as static
        if let lastStatic = settings.lastStaticGoal {
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.flooredManualTarget(lastStatic)
        }
        // Clear adaptive state to avoid stale data when re-activating later
        settings.tdeeLastRecalibratedAt = nil
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings)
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
