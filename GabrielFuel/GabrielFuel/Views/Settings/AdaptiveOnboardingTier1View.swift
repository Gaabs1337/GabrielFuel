import SwiftUI
import SwiftData

/// Single-sheet onboarding for users with sufficient existing data (≥14d logs + ≥5 weighings).
/// Captures only Mode/Rate/Target — TDEE is computed from existing data on save.
struct AdaptiveOnboardingTier1View: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    @Query private var weighings: [WeightEntry]
    @Query private var logs: [LogEntry]

    @State private var mode: GoalMode = .cut
    @State private var rate: Double = -0.5
    @State private var hasTargetWeight: Bool = false
    @State private var targetWeight: Double = 75

    init(settings: UserSettings) {
        self.settings = settings
        // Start from the current plan instead of always proposing -0,5 kg.
        _mode = State(initialValue: settings.goalMode ?? .cut)
        _rate = State(initialValue: settings.weeklyRateKg ?? -0.5)
        _hasTargetWeight = State(initialValue: settings.targetWeightKg != nil)
        _targetWeight = State(initialValue: settings.targetWeightKg ?? 75)
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _logs = Query(filter: #Predicate<LogEntry> { $0.date >= cutoff })
    }

    var rateRange: ClosedRange<Double> {
        switch mode {
        case .cut: return -1.0 ... -0.1
        case .maintain: return 0...0
        case .bulk: return 0.1 ... 0.5
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                // Hero
                Section {
                    VStack(spacing: 4) {
                        Text("ADAPTIVER MODUS")
                            .font(.appPill).tracking(1.5)
                            .foregroundStyle(Color.seaGlass)
                        Text("Setup")
                            .font(.appTitle)
                            .foregroundStyle(Color.textPrimary)
                        Text("Basierend auf deinen letzten 14 Tagen.")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                            .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section("Modus") {
                    Picker("Ziel", selection: $mode) {
                        ForEach(GoalMode.allCases, id: \.self) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) { _, newMode in
                        switch newMode {
                        case .cut: rate = -0.5
                        case .maintain: rate = 0
                        case .bulk: rate = 0.25
                        }
                    }
                }

                if mode != .maintain {
                    Section("Rate") {
                        HStack {
                            Text(String(german: "%.2f kg/Woche", rate))
                                .font(.appNumericSm)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                        }
                        Slider(value: $rate, in: rateRange, step: 0.05)
                            .tint(Color.seaGlass)
                    }
                }

                Section("Zielgewicht (optional)") {
                    Toggle("Zielgewicht festlegen", isOn: $hasTargetWeight)
                        .font(.appHeadline)
                    if hasTargetWeight {
                        HStack {
                            TextField("75", value: $targetWeight, format: .number)
                                .keyboardType(.decimalPad)
                            Text("kg")
                                .font(.appBody)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                }
            }
            .themedForm()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .decimalKeyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    activate()
                    dismiss()
                } label: {
                    Text("Aktivieren")
                        .primaryCTAStyle()
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
        }
    }

    private func activate() {
        // Same windows and trend maths as the weekly check-in: whole calendar days
        // and an interpolated 14-day trend change (a stale point from e.g. 18 days
        // ago used to be treated as exactly 14 days old).
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let cutoff14d = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        let logs14d = logs.filter { $0.date >= cutoff14d }
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let tdee = TrendWeightCalculator.trendChange(overDays: 14, in: trendPoints).flatMap {
            AdaptiveAlgorithmService.tdeeFromUserData(
                logs14d: logs14d,
                trendChange14d: $0,
                referenceTarget: settings.dailyCalorieGoal
            )
        }

        // Restarting the setup while adaptive is on must not replace the
        // user's own goal with the adaptive one.
        if !settings.adaptiveModeEnabled { settings.lastStaticGoal = settings.dailyCalorieGoal }
        settings.adaptiveModeEnabled = true
        settings.goalMode = mode
        settings.weeklyRateKg = mode == .maintain ? 0 : rate
        settings.targetWeightKg = (mode != .maintain && hasTargetWeight && targetWeight >= 30 && targetWeight <= 300) ? targetWeight : nil
        settings.initialTDEE = tdee
        settings.tdeeSource = .userData
        settings.tdeeLastRecalibratedAt = Date()

        // Initial daily target = TDEE adjusted for goal rate
        if let tdee = tdee {
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.initialTarget(
                tdee: tdee, goalRateKgPerWeek: mode == .maintain ? 0 : rate
            )
        }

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
}
