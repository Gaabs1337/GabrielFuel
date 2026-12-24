import SwiftUI
import SwiftData
import UserNotifications

/// Multi-step first-launch onboarding. Presented as a full-screen cover when
/// `UserSettings.hasSeenOnboarding == false`. User can skip at any time via the
/// "Überspringen" button. Last step writes `hasSeenOnboarding = true`.
struct OnboardingFlow: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Bindable var settings: UserSettings

    @State private var pageIndex: Int = 0

    // Goal-page inputs (replaces the legacy "type a number" goal field).
    // Defaults are intentionally generic so a user who skips most of the page still
    // gets a plausible calorie target rather than 2000-for-everyone.
    @State private var goalMode: GoalMode = .maintain
    @State private var weeklyRate: Double = 0
    @State private var onboardingSex: Sex = .male
    @State private var birthYear: Int = Calendar.current.component(.year, from: Date()) - 30
    @State private var heightCm: Double = 175
    @State private var currentWeightKg: Double = 75
    /// True once the user actually edits the weight field. Gates the seed
    /// WeightEntry in complete(): the 75-kg @State default made the old
    /// `currentWeightKg > 0` guard a tautology, so skipping onboarding
    /// fabricated a phantom 75-kg weigh-in as the lifetime baseline.
    @State private var weightEdited = false
    /// nil = use computed value, non-nil = user manually overrode in the kcal field.
    @State private var goalOverride: Double? = nil

    private let totalPages = 6  // Welcome, Logging, Adaptive, HK, Push, Goal

    var body: some View {
        ZStack {
            // Subtle vertical gradient on bgPrimary so the hero stays editorial,
            // not the orange wash of the legacy flow.
            LinearGradient(
                colors: [Color.bgPrimary, Color.bgSecondary],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar: skip + progress
                HStack {
                    if pageIndex < totalPages - 1 {
                        Button("Überspringen") { complete() }
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    Text("\(pageIndex + 1) / \(totalPages)")
                        .font(.appCaption.monospacedDigit())
                        .foregroundStyle(Color.textTertiary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                Spacer(minLength: 0)

                // Pages
                TabView(selection: $pageIndex) {
                    welcomePage.tag(0)
                    loggingPage.tag(1)
                    adaptivePage.tag(2)
                    healthKitPage.tag(3)
                    pushPage.tag(4)
                    goalPage.tag(5)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .padding(.top, 20)
                .indexViewStyle(.page(backgroundDisplayMode: .never))

                // Bottom navigation
                HStack(spacing: 12) {
                    if pageIndex > 0 {
                        Button {
                            withAnimation { pageIndex -= 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .heavy))
                                .foregroundStyle(Color.textPrimary)
                                .frame(width: 44, height: 44)
                                .background(Color.bgSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: nextOrComplete) {
                        Text(pageIndex == totalPages - 1 ? "Los geht's" : "Weiter")
                            .primaryCTAStyle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("onboarding.next")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .decimalKeyboardDoneButton()
        }
    }

    // MARK: Pages

    private var welcomePage: some View {
        VStack(spacing: 24) {
            // Letter-tile style hero glyph using seaGlass instead of orange.
            LetterTile(systemImage: "fork.knife.circle.fill", tint: .seaGlass, size: 112)

            VStack(spacing: 8) {
                Text("WILLKOMMEN")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("GabrielFuel")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Werbefrei. Privat. Mit echtem adaptivem Algorithmus.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
        }
    }

    private var loggingPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("FUNKTION")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Mahlzeiten loggen")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
            }
            .padding(.horizontal, 24)

            Text("Tippe auf der Startseite auf eine Mahlzeit (Frühstück, Mittag, Abend, Snacks) oder den + Button.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 24)

            VStack(spacing: 14) {
                bulletRow(icon: "magnifyingglass", color: .seaGlass,
                          title: "Suche",
                          text: "Lokale Datenbank + OpenFoodFacts (DACH-Raum bevorzugt)")
                bulletRow(icon: "barcode.viewfinder", color: .seaGlass,
                          title: "Barcode-Scan",
                          text: "Kamera scannt EAN/UPC, ruft Nährwerte ab")
                bulletRow(icon: "plus.circle", color: .seaGlass,
                          title: "Quick-Add",
                          text: "Nur Kalorien eingeben, in 5 Sekunden geloggt")
                bulletRow(icon: "book.closed", color: .seaGlass,
                          title: "Mahlzeiten",
                          text: "Wiederkehrende Mahlzeiten speichern und mit einem Tap loggen")
            }
            .padding(.horizontal, 24)
            Spacer()
        }
    }

    private var adaptivePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("KERN-FEATURE")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Adaptiver Modus")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
            }
            .padding(.horizontal, 24)

            Text("Statt eines starren Kalorienziels passt sich dein Plan wöchentlich an deinen echten Verlauf an.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 24)

            VStack(spacing: 12) {
                bulletRow(icon: "chart.line.uptrend.xyaxis", color: .seaGlass,
                          title: "EWMA-Trend-Gewicht",
                          text: "Glättet Wasser-Schwankungen — du siehst die echte Entwicklung")
                bulletRow(icon: "calendar.badge.clock", color: .seaGlass,
                          title: "Wöchentlicher Check-in",
                          text: "Sonntag: Empfehlung mit Forecast. Du übernimmst, editierst oder skippst.")
                bulletRow(icon: "shield.fill", color: .warningRed,
                          title: "Sanft & ehrlich",
                          text: "Maximal ±150 kcal/Woche. Bei zu wenig Daten: keine Empfehlung.")
            }
            .padding(.horizontal, 24)

            Text("Aktivierst du später unter Einstellungen → Tagesziel.")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
                .padding(.horizontal, 24)
            Spacer()
        }
    }

    @State private var hkRequested = false
    @State private var hkGranted = false

    /// Apple-Health rationale screen. Shows WHY we want access BEFORE calling
    /// `requestAuthorization` — soft-permission pattern per Stage 4 spec.
    private var healthKitPage: some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                Text("APPLE HEALTH")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Kalorien & Aktivität synchronisieren?")
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
            }

            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 72, weight: .heavy))
                .foregroundStyle(Color.healthKitRed)

            Text("Wir lesen Schritte und Energieumsatz und schreiben deine Kalorien zurück. Verbessert die TDEE-Schätzung des adaptiven Modus erheblich. Funktioniert auch ohne — du kannst es jederzeit später aktivieren.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if hkGranted {
                Label("Verbunden", systemImage: "checkmark.circle.fill")
                    .font(.appHeadline)
                    .foregroundStyle(Color.seaGlass)
            } else if !hkRequested {
                Button {
                    Task { await requestHealthKit() }
                } label: {
                    Text("Apple Health-Zugriff erlauben")
                        .primaryCTAStyle()
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
            } else {
                Text("OK — wir machen ohne weiter.")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    @State private var pushRequested = false
    @State private var pushGranted = false
    @State private var reminderHour: Int = 19

    /// Notifications rationale screen — same soft-permission pattern.
    private var pushPage: some View {
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text("ERINNERUNGEN")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Sanfte Reminder?")
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
            }

            Image(systemName: "bell.badge.fill")
                .font(.system(size: 64, weight: .heavy))
                .foregroundStyle(Color.seaGlass)

            Text("Optional — täglicher Logging-Reminder + Sonntag-Check-in (nur wenn adaptiver Modus aktiv). Kein Werbe-Push, kein Spam.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if pushGranted {
                Label("Erlaubt", systemImage: "checkmark.circle.fill")
                    .font(.appHeadline)
                    .foregroundStyle(Color.seaGlass)
                VStack(spacing: 8) {
                    Text("Tägliche Erinnerung um")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                    Picker("Stunde", selection: $reminderHour) {
                        ForEach(6...23, id: \.self) { h in
                            Text(String(format: "%02d:00", h)).tag(h)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 120)
                }
            } else if !pushRequested {
                Button {
                    Task { await requestPush() }
                } label: {
                    Text("Erinnerungen erlauben")
                        .primaryCTAStyle()
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
            } else {
                Text("OK — wir machen ohne weiter.")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private var rateRange: ClosedRange<Double> {
        switch goalMode {
        case .cut: return -1.0 ... -0.1
        case .maintain: return 0...0
        case .bulk: return 0.1 ... 0.5
        }
    }

    /// Mifflin-St. Jeor BMR × 1.5 (moderate activity) + goal-rate adjustment in kcal.
    /// 7700 kcal = 1 kg of body weight (kcalPerKg constant). Floor at 1200 kcal so an
    /// aggressive cut with low body weight can't surface a dangerously low default.
    private var computedDailyTarget: Double {
        let age = MifflinStJeor.ageInYears(birthYear: birthYear)
        let bmr = MifflinStJeor.bmr(
            sex: onboardingSex,
            weightKg: max(currentWeightKg, 30),
            heightCm: max(heightCm, 100),
            ageYears: max(age, 14)
        )
        let tdee = bmr * 1.5
        let rateAdjustment = goalMode == .maintain ? 0 : (weeklyRate * AdaptiveAlgorithmService.kcalPerKg) / 7
        return AdaptiveAlgorithmService.flooredCalorieTarget(tdee + rateAdjustment)
    }

    private var goalPage: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text("DEIN PLAN")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Ziel & Werte")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
            }
            .padding(.top, 4)

            Form {
                Section("Was ist dein Ziel?") {
                    Picker("Ziel", selection: $goalMode) {
                        ForEach(GoalMode.allCases, id: \.self) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: goalMode) { _, newMode in
                        // Reset rate to a sensible default for the chosen direction; matches
                        // AdaptiveOnboardingTier1View defaults.
                        switch newMode {
                        case .cut: weeklyRate = -0.5
                        case .maintain: weeklyRate = 0
                        case .bulk: weeklyRate = 0.25
                        }
                    }
                    if goalMode != .maintain {
                        HStack {
                            Text(String(german: "%.2f kg/Woche", weeklyRate))
                                .font(.appNumericSm)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                        }
                        Slider(value: $weeklyRate, in: rateRange, step: 0.05)
                            .tint(Color.seaGlass)
                    }
                }

                Section("Deine Werte") {
                    Picker("Geschlecht", selection: $onboardingSex) {
                        Text("Männlich").tag(Sex.male)
                        Text("Weiblich").tag(Sex.female)
                    }
                    Stepper(value: $birthYear, in: 1920...(Calendar.current.component(.year, from: Date()) - 14)) {
                        HStack {
                            Text("Geburtsjahr")
                            Spacer()
                            Text("\(String(birthYear))")
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    HStack {
                        Text("Größe")
                        Spacer()
                        TextField("175", value: $heightCm, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                        Text("cm").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        Text("Aktuelles Gewicht")
                        Spacer()
                        TextField("75", value: $currentWeightKg, format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            .onChange(of: currentWeightKg) { _, _ in weightEdited = true }
                        Text("kg").foregroundStyle(Color.textSecondary)
                    }
                }

                Section("Tägliches Kalorienziel") {
                    HStack {
                        TextField(
                            "\(Int(computedDailyTarget))",
                            value: Binding(
                                get: { goalOverride ?? computedDailyTarget },
                                set: { goalOverride = $0 }
                            ),
                            format: .number
                        )
                        .keyboardType(.numberPad)
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.textPrimary)
                        .multilineTextAlignment(.center)
                        Text("kcal").font(.appHeadline).foregroundStyle(Color.textSecondary)
                    }
                    if goalOverride != nil && Int(goalOverride ?? 0) != Int(computedDailyTarget) {
                        Button("Berechneten Wert übernehmen (\(Int(computedDailyTarget)) kcal)") {
                            goalOverride = nil
                        }
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                    } else {
                        Text("Automatisch berechnet aus deinen Werten. Du kannst überschreiben (mindestens 1.200 kcal).")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: Helpers

    private func bulletRow(icon: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // Letter-tile glyph for parity with the rest of the app
            LetterTile(systemImage: icon, tint: color)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.appHeadline).foregroundStyle(Color.textPrimary)
                Text(text).font(.appBody).foregroundStyle(Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nextOrComplete() {
        if pageIndex < totalPages - 1 {
            withAnimation { pageIndex += 1 }
        } else {
            complete()
        }
    }

    private func requestHealthKit() async {
        hkRequested = true
        guard healthKitService.isAvailable else { return }
        do {
            try await healthKitService.requestAuthorization()
            await MainActor.run {
                let authorized = !healthKitService.dietaryWriteDenied
                hkGranted = authorized
                settings.healthKitSyncEnabled = authorized
                if authorized {
                    StepWidgetSync.shared.start()
                }
            }
        } catch {
            // Permission denied — user can opt in later in Settings
        }
    }

    private func requestPush() async {
        pushRequested = true
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            await MainActor.run {
                pushGranted = granted
                if granted {
                    settings.wantsLoggingReminder = true
                    settings.loggingReminderHour = reminderHour
                    // Sunday check-in reminder defaults to enabled when adaptive mode activates;
                    // not turned on here yet because adaptive isn't activated during onboarding.
                }
            }
        } catch {
            // Permission denied — user can opt in later
        }
    }

    private func complete() {
        // Persist any remaining state
        if pushGranted {
            settings.loggingReminderHour = reminderHour
        }
        // Goal-page outputs — written unconditionally so a "skip" still leaves a
        // sane initial state instead of the legacy hard-coded 2000.
        settings.sex = onboardingSex
        settings.birthYear = birthYear
        settings.heightCm = heightCm
        settings.goalMode = goalMode
        settings.weeklyRateKg = goalMode == .maintain ? 0 : weeklyRate
        // Floor a manual override so a fat-fingered or emptied field can't persist
        // as an unsafe goal — same minimum as every computed target.
        settings.dailyCalorieGoal = goalOverride.map(AdaptiveAlgorithmService.flooredManualTarget)
            ?? computedDailyTarget

        // Seed the weight chart so adaptive-mode prerequisites (≥5 weighings) start
        // with a baseline. Only inserts when the user actually provided a value —
        // `weightEdited` (not `> 0`, which the 75-kg default always satisfied, so a
        // skipped onboarding fabricated a phantom 75-kg baseline weigh-in).
        if weightEdited && currentWeightKg >= 30 && currentWeightKg <= 300 {
            let entry = WeightEntry(weight: currentWeightKg, date: Date())
            modelContext.insert(entry)
            if settings.healthKitSyncEnabled {
                let weight = entry.weight
                let date = entry.date
                let id = entry.id
                Task {
                    _ = await healthKitService.mirrorWeight(weight, date: date, externalId: id)
                }
            }
        }

        settings.hasSeenOnboarding = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        // Schedule notifications now that user prefs are written
        let want = settings.wantsLoggingReminder
        let hour = settings.loggingReminderHour
        let wantCheckin = settings.wantsCheckinReminder
        let adaptive = settings.adaptiveModeEnabled
        Task {
            await NotificationScheduler.applyCurrentSettings(
                wantsLoggingReminder: want,
                loggingHour: hour,
                wantsCheckinReminder: wantCheckin,
                adaptiveModeEnabled: adaptive
            )
        }
    }
}
