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
                            Text(String(format: "%.2f kg/Woche", rate))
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
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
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
                        .font(.appHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.seaGlass)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: Color.seaGlass.opacity(0.25), radius: 14, y: 6)
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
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
