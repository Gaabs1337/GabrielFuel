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
    @State private var showSexPicker: Bool = false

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
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .decimalKeyboardDoneButton()
        }
    }

    // MARK: - Hero helpers

    private func hero(_ overline: String, _ title: String, _ subtitle: String? = nil) -> some View {
        VStack(spacing: 4) {
            Text(overline)
                .font(.appPill).tracking(1.5)
                .foregroundStyle(Color.seaGlass)
            Text(title)
                .font(.appTitle)
                .foregroundStyle(Color.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func ctaButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .primaryCTAStyle()
        }
        .buttonStyle(.plain)
    }

    // MARK: - Steps

    private var demographicsView: some View {
        Form {
            Section {
                hero("ADAPTIVER MODUS", "Über dich", "Schritt 1 von 3")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                Button {
                    showSexPicker = true
                } label: {
                    HStack {
                        Text("Geschlecht")
                            .font(.appHeadline)
                            .foregroundStyle(Color.textPrimary)
                        Spacer()
                        Text(sex == .male ? "Männlich" : "Weiblich")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.textTertiary)
                    }
                }
                .buttonStyle(.plain)
                Stepper(value: $birthYear, in: 1900...(currentYear - 14)) {
                    Text("Geburtsjahr: \(birthYear)")
                        .font(.appHeadline)
                        .monospacedDigit()
                }
                HStack {
                    Text("Größe")
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    TextField("175", value: $heightCm, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                    Text("cm")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            Section {
                ctaButton("Weiter") { step = 1 }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        }
        .sheet(isPresented: $showSexPicker) {
            SelectionSheet(
                overline: "DEMOGRAFIE",
                title: "Geschlecht",
                options: [
                    (Sex.male, "Männlich"),
                    (Sex.female, "Weiblich")
                ],
                selected: $sex
            )
            .presentationDetents([.height(320)])
            .presentationDragIndicator(.hidden)
        }
    }

    private var healthKitPromptView: some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                Text("APPLE HEALTH")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Verbessert die Genauigkeit")
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Schritt 2 von 3")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.top, 4)
            }
            .padding(.top, 8)

            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 64, weight: .heavy))
                .foregroundStyle(Color.healthKitRed)

            Text("Mit Apple Health-Zugriff kann ich deinen Energieumsatz präzise schätzen, statt zu raten. Auch wenn du den Adaptiv-Modus später wechselst, hilft es überall in der App.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Spacer()

            VStack(spacing: 12) {
                ctaButton("Apple Health verbinden") {
                    Task { await connectHealthKit() }
                }
                Button("Ohne Apple Health fortfahren") {
                    step = 2
                }
                .font(.appHeadline)
                .foregroundStyle(Color.textSecondary)
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .padding()
    }

    private var goalView: some View {
        Form {
            Section {
                hero("ADAPTIVER MODUS", "Dein Ziel", "Schritt 3 von 3")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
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
                        Text(String(format: "%.2f kg/Woche", rate))
                            .font(.appNumericSm)
                            .foregroundStyle(Color.textPrimary)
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
            Section {
                ctaButton("Aktivieren") {
                    Task { await activate() }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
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
            await MainActor.run {
                if healthKitService.isAvailable && !healthKitService.dietaryWriteDenied {
                    settings.healthKitSyncEnabled = true
                    StepWidgetSync.shared.start()
                }
            }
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

        // Newest by DATE — the @Query has no sort descriptor, so `.last` was an
        // arbitrary (insertion-ordered) row; an HK backfill or a backdated manual
        // weigh-in could feed a stale weight into the BMR/TDEE below.
        let weight = weighings.max(by: { $0.date < $1.date })?.weight ?? 75 // fallback if no weighing exists yet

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
            let safeHeight = min(max(heightCm, 100), 250)
            let effectiveRate = mode == .maintain ? 0 : rate
            settings.adaptiveModeEnabled = true
            settings.sex = sex
            settings.birthYear = birthYear
            settings.heightCm = safeHeight
            settings.goalMode = mode
            settings.weeklyRateKg = effectiveRate
            settings.targetWeightKg = (mode != .maintain && hasTargetWeight && targetWeight >= 30 && targetWeight <= 300) ? targetWeight : nil
            settings.lastStaticGoal = settings.dailyCalorieGoal
            settings.initialTDEE = tdee
            settings.tdeeSource = tdeeSource
            settings.tdeeLastRecalibratedAt = Date()

            // Same floor the weekly check-in enforces, so no tier can seed an
            // unsafe or negative goal.
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.initialTarget(
                tdee: tdee, goalRateKgPerWeek: effectiveRate
            )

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

            dismiss()
        }
    }
}
