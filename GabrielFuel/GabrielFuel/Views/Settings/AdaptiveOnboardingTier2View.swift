import SwiftUI
import SwiftData

/// Multi-step onboarding for new users without sufficient existing data.
/// Step 1: demographics. Step 2: HealthKit permission prompt. Step 3: goal definition.
struct AdaptiveOnboardingTier2View: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var weighings: [WeightEntry]

    @State private var step: Int = 0

    @State private var sex: Sex = .male
    @State private var birthYear: Int = 1990
    @State private var heightCm: Double = 175

    @State private var mode: GoalMode = .cut
    @State private var rate: Double = -0.5
    @State private var hasTargetWeight: Bool = false
    @State private var targetWeight: Double = 75

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case 0: demographicsView
                case 1: healthKitPromptView
                case 2: goalView
                default: EmptyView()
                }
            }
            .navigationTitle("Adaptiver Modus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
    }

    private var demographicsView: some View {
        Form {
            Section("Über dich") {
                Picker("Geschlecht", selection: $sex) {
                    Text("Männlich").tag(Sex.male)
                    Text("Weiblich").tag(Sex.female)
                }
                Stepper(value: $birthYear, in: 1900...currentYear) {
                    Text("Geburtsjahr: \(birthYear)").monospacedDigit()
                }
                HStack {
                    Text("Größe")
                    Spacer()
                    TextField("175", value: $heightCm, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                    Text("cm").foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Weiter") { step = 1 }
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var healthKitPromptView: some View {
        VStack(spacing: 24) {
            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 64))
                .foregroundStyle(.red)
            Text("Apple Health verbessert die Genauigkeit")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("Mit Apple Health-Zugriff kann ich deinen Energieumsatz präzise schätzen, statt zu raten. Auch wenn du den Adaptiv-Modus später wechselst, hilft es überall in der App.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            Spacer()
            Button("Apple Health verbinden") {
                Task { await connectHealthKit() }
            }
            .buttonStyle(.borderedProminent)
            Button("Ohne Apple Health fortfahren") {
                step = 2
            }
            .padding(.bottom)
        }
        .padding()
    }

    private var goalView: some View {
        Form {
            Section("Modus") {
                Picker("Ziel", selection: $mode) {
                    ForEach(GoalMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: mode) { _, m in
                    switch m {
                    case .cut: rate = -0.5
                    case .maintain: rate = 0
                    case .bulk: rate = 0.25
                    }
                }
            }
            if mode != .maintain {
                Section("Rate") {
                    HStack {
                        Text(String(format: "%.2f kg/Woche", rate)).monospacedDigit()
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
            Section {
                Button("Aktivieren") {
                    Task { await activate() }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var rateRange: ClosedRange<Double> {
        switch mode {
        case .cut: return -1.0 ... -0.1
        case .maintain: return 0...0
        case .bulk: return 0.1 ... 0.5
        }
    }

    private func connectHealthKit() async {
        do {
            try await healthKitService.requestAuthorization()
        } catch {
            // Permission denied is fine — Tier 4 fallback still works
        }
        step = 2
    }

    private func activate() async {
        let age = MifflinStJeor.ageInYears(birthYear: birthYear)

        // Determine the highest-tier TDEE we can compute
        let basal = await healthKitService.basalEnergy14d()
        let active = await healthKitService.activeEnergy14d()
        var tdee: Double = 0
        var tdeeSource: TDEESource = .mifflin

        let weight = weighings.last?.weight ?? 75 // fallback if no weighing exists yet

        if let healthKitTDEE = AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active) {
            tdee = healthKitTDEE
            tdeeSource = .healthKitEnergy
        } else {
            let medianSteps = await healthKitService.medianSteps14d()
            if medianSteps > 0 {
                tdee = AdaptiveAlgorithmService.tdeeFromSteps(
                    sex: sex, weightKg: weight, heightCm: heightCm, ageYears: age, medianSteps: medianSteps
                )
                tdeeSource = .healthKitSteps
            } else {
                tdee = AdaptiveAlgorithmService.tdeeFallbackMifflin(
                    sex: sex, weightKg: weight, heightCm: heightCm, ageYears: age
                )
                tdeeSource = .mifflin
            }
        }

        await MainActor.run {
            settings.adaptiveModeEnabled = true
            settings.sex = sex
            settings.birthYear = birthYear
            settings.heightCm = heightCm
            settings.goalMode = mode
            settings.weeklyRateKg = rate
            settings.targetWeightKg = hasTargetWeight ? targetWeight : nil
            settings.lastStaticGoal = settings.dailyCalorieGoal
            settings.initialTDEE = tdee
            settings.tdeeSource = tdeeSource
            settings.tdeeLastRecalibratedAt = Date()

            let initialTarget = tdee + (rate * AdaptiveAlgorithmService.kcalPerKg) / 7
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.quantizeTo25(initialTarget)

            dismiss()
        }
    }
}
