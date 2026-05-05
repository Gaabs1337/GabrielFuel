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
                            Text(String(format: "%.2f kg/Woche", rate))
                                .monospacedDigit()
                            Spacer()
                        }
                        Slider(value: $rate, in: rateRange, step: 0.05)
                    }
                }

                Section("Zielgewicht (optional)") {
                    Toggle("Zielgewicht festlegen", isOn: $hasTargetWeight)
                    if hasTargetWeight {
                        HStack {
                            TextField("75", value: $targetWeight, format: .number)
                                .keyboardType(.decimalPad)
                            Text("kg").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Adaptiver Modus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aktivieren") {
                        activate()
                        dismiss()
                    }
                }
            }
        }
    }

    private func activate() {
        // Compute Tier-1 TDEE from existing data
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
        let logs14d = logs.filter { $0.date >= cutoff14d }
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend ?? 0
        let trend14dAgo = trendPoints.last(where: { $0.date <= cutoff14d })?.trend ?? trendToday
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs14d,
            trendChange14d: trendToday - trend14dAgo
        )

        settings.adaptiveModeEnabled = true
        settings.goalMode = mode
        settings.weeklyRateKg = rate
        settings.targetWeightKg = hasTargetWeight ? targetWeight : nil
        settings.lastStaticGoal = settings.dailyCalorieGoal
        settings.initialTDEE = tdee
        settings.tdeeSource = .userData
        settings.tdeeLastRecalibratedAt = Date()

        // Initial daily target = TDEE adjusted for goal rate
        if let tdee = tdee {
            let initialTarget = tdee + (rate * AdaptiveAlgorithmService.kcalPerKg) / 7
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.quantizeTo25(initialTarget)
        }
    }
}
