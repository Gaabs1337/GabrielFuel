import SwiftUI
import SwiftData

struct SettingsView: View {
    @AppStorage("fastingCardVisible") private var fastingCardVisible = true
    @AppStorage(AppAppearance.storageKey) private var appearanceRaw: String = AppAppearance.system.rawValue
    @Environment(\.modelContext) private var modelContext
    @Query private var settings: [UserSettings]
    @EnvironmentObject private var healthKitService: HealthKitService
    @EnvironmentObject private var workoutService: WorkoutService
    @State private var showDeleteConfirmation = false
    @State private var deleteDoubleConfirmRequested = false
    @State private var showDeleteDoubleConfirmation = false
    @State private var syncStatus: String = ""
    @State private var showGoalSheet = false

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    private var logCSVExport: LazyCSVExport {
        let context = modelContext
        return LazyCSVExport(fileName: "GabrielFuel-Mahlzeiten.csv") {
            await MainActor.run {
                let entries = (try? context.fetch(FetchDescriptor<LogEntry>())) ?? []
                return CSVExporter.exportLogEntries(entries)
            }
        }
    }

    private var weightCSVExport: LazyCSVExport {
        let context = modelContext
        return LazyCSVExport(fileName: "GabrielFuel-Gewicht.csv") {
            await MainActor.run {
                let weights = (try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []
                return CSVExporter.exportWeightEntries(weights)
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                // Hero header section (matches Home pattern)
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Einstellungen")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                        Text("Ziele, Dienste und deine Daten")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 16)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section("Tagesziel") {
                    Button(action: { showGoalSheet = true }) {
                        HStack(spacing: 12) {
                            LetterTile(systemImage: "scalemass.fill", tint: .seaGlass)
                            VStack(alignment: .leading, spacing: 2) {
                                let formattedGoal = NutritionCalculator.formatGroupedCalories(
                                    currentSettings.dailyCalorieGoal,
                                    useKJ: currentSettings.useKilojoules
                                )
                                if currentSettings.adaptiveModeEnabled {
                                    Text("Kalorienziel").font(.appHeadline).foregroundStyle(Color.textPrimary)
                                    Text("\(formattedGoal) · Adaptiv")
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textTertiary)
                                } else {
                                    Text("Tägliches Kalorienziel").font(.appHeadline).foregroundStyle(Color.textPrimary)
                                    Text(formattedGoal)
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textTertiary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .foregroundStyle(Color.textPrimary)

                    HStack(spacing: 12) {
                        LetterTile(systemImage: "drop.fill", tint: .seaGlass)
                        Stepper(
                            value: Binding(
                                get: { currentSettings.dailyWaterGoalMl },
                                set: { newValue in
                                    currentSettings.dailyWaterGoalMl = newValue
                                    WidgetSnapshotWriter.refreshToday(context: modelContext, settings: currentSettings)
                                }
                            ),
                            in: 500...6000,
                            step: 250
                        ) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Wasserziel")
                                    .font(.appHeadline)
                                    .foregroundStyle(Color.textPrimary)
                                Text(String(german: "%.2f L", Double(currentSettings.dailyWaterGoalMl) / 1000.0)
                                    .replacingOccurrences(of: ".", with: ","))
                                    .font(.appCaption)
                                    .foregroundStyle(Color.textTertiary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }

                Section("Makro-Ziele (optional)") {
                    OptionalGoalRow(macro: .protein, label: "Protein", unit: "g", value: Binding(
                        get: { currentSettings.proteinGoal },
                        set: {
                            currentSettings.proteinGoal = $0
                            WidgetSnapshotWriter.refreshToday(context: modelContext, settings: currentSettings)
                        }
                    ))
                    OptionalGoalRow(macro: .carbs, label: "Kohlenhydrate", unit: "g", value: Binding(
                        get: { currentSettings.carbsGoal },
                        set: {
                            currentSettings.carbsGoal = $0
                            WidgetSnapshotWriter.refreshToday(context: modelContext, settings: currentSettings)
                        }
                    ))
                    OptionalGoalRow(macro: .fat, label: "Fett", unit: "g", value: Binding(
                        get: { currentSettings.fatGoal },
                        set: {
                            currentSettings.fatGoal = $0
                            WidgetSnapshotWriter.refreshToday(context: modelContext, settings: currentSettings)
                        }
                    ))
                }

                Section("Darstellung") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            LetterTile(systemImage: "circle.lefthalf.filled", tint: .seaGlass)
                            Text("Erscheinungsbild")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                        }
                        Picker("Erscheinungsbild", selection: $appearanceRaw) {
                            ForEach(AppAppearance.allCases) { mode in
                                Text(mode.label).tag(mode.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityLabel("Erscheinungsbild")
                    }
                    .padding(.vertical, 2)

                    HStack(spacing: 12) {
                        LetterTile(systemImage: "flame.fill", tint: .seaGlass)
                        Toggle("Kilojoule anzeigen", isOn: Binding(
                            get: { currentSettings.useKilojoules },
                            set: { currentSettings.useKilojoules = $0 }
                        ))
                        .font(.appHeadline)
                    }
                }

                if healthKitService.isAvailable {
                    Section("Apple Health") {
                        HStack(spacing: 12) {
                            LetterTile(systemImage: "heart.fill", tint: .healthKitRed)
                            Toggle("Apple Health Sync", isOn: Binding(
                                get: { currentSettings.healthKitSyncEnabled },
                                set: { newValue in
                                    currentSettings.healthKitSyncEnabled = newValue
                                    if newValue {
                                        Task {
                                            do {
                                                try await healthKitService.requestAuthorization()
                                                // requestAuthorization succeeds even when the user
                                                // denies — only the share status reveals the denial.
                                                await MainActor.run {
                                                    if healthKitService.dietaryWriteDenied {
                                                        syncStatus = "" // persistent warning row below takes over
                                                        StepWidgetSync.shared.stop()
                                                    } else {
                                                        syncStatus = "Verbunden"
                                                        StepWidgetSync.shared.start()
                                                    }
                                                }
                                            } catch {
                                                await MainActor.run {
                                                    currentSettings.healthKitSyncEnabled = false
                                                    syncStatus = "Berechtigung abgelehnt"
                                                    StepWidgetSync.shared.stop()
                                                }
                                            }
                                        }
                                    } else {
                                        StepWidgetSync.shared.stop()
                                    }
                                }
                            ))
                            .font(.appHeadline)
                        }
                        if currentSettings.healthKitSyncEnabled && healthKitService.authorizationStatus == .sharingDenied {
                            Label(
                                "Health blockiert Schreibzugriffe – Einträge werden nicht synchronisiert. Aktiviere GabrielFuel in der Health-App unter Profil → Apps.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.appCaption)
                            .foregroundStyle(Color.warningRed)
                        }
                        if !syncStatus.isEmpty {
                            Text(syncStatus).font(.appCaption).foregroundStyle(Color.textSecondary)
                        }
                        if let lastSync = currentSettings.healthKitLastSync {
                            Text("Letzter Sync: \(lastSync.formatted(.dateTime.day().month().hour().minute()))")
                                .font(.appCaption).foregroundStyle(Color.textSecondary)
                        }
                    }
                }

                Section {
                    Toggle("Fasten-Karte auf Heute", isOn: $fastingCardVisible)
                        .tint(Color.seaGlass)
                } header: {
                    Text("Intervallfasten")
                } footer: {
                    Text("Timer mit Körperphasen, Live-Aktivität und Erinnerung, wenn dein Ziel erreicht ist.")
                }

                Section("Benachrichtigungen") {
                    NavigationLink {
                        NotificationSettingsView(settings: currentSettings)
                    } label: {
                        HStack(spacing: 12) {
                            LetterTile(systemImage: "bell.fill", tint: .seaGlass)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Erinnerungen").font(.appHeadline).foregroundStyle(Color.textPrimary)
                                if currentSettings.wantsLoggingReminder {
                                    Text("Täglich \(String(format: "%02d:00", currentSettings.loggingReminderHour ?? 19))")
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textTertiary)
                                } else {
                                    Text("Aus")
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textTertiary)
                                }
                            }
                            Spacer()
                        }
                    }
                }

                BackupSettingsSection()

                Section("Export") {
                    ShareLink(
                        item: logCSVExport,
                        preview: SharePreview("Mahlzeiten Export")
                    ) {
                        HStack(spacing: 12) {
                            LetterTile(systemImage: "square.and.arrow.up", tint: .seaGlass)
                            Text("Mahlzeiten als CSV exportieren")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                        }
                    }
                    ShareLink(
                        item: weightCSVExport,
                        preview: SharePreview("Gewicht Export")
                    ) {
                        HStack(spacing: 12) {
                            LetterTile(systemImage: "square.and.arrow.up", tint: .seaGlass)
                            Text("Gewicht als CSV exportieren")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                        }
                    }
                }

                Section("Datenschutz") {
                    HStack(alignment: .top, spacing: 12) {
                        LetterTile(systemImage: "hand.raised.fill", tint: .seaGlass)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Deine Daten bleiben bei dir")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                            Text("Gewicht, Ernährung und Gesundheitsdaten werden lokal auf diesem Gerät verarbeitet. Es gibt kein Werbe-Tracking und kein GabrielFuel-Konto.")
                                .font(.appCaption)
                                .foregroundStyle(Color.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Nur wenn du die Online-Produktsuche oder den Barcode-Scan nutzt, wird der Suchbegriff bzw. Barcode an OpenFoodFacts gesendet.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }

                Section("Datenquellen") {
                    Text("Nährwertdaten: Bundeslebensmittelschlüssel (BLS) 4.0 © Max-Rubner-Institut (CC BY 4.0) · OpenFoodFacts (ODbL)")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }

                Section {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("Alle Daten löschen")
                                .font(.appHeadline)
                            Spacer()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.bgPrimary)
            .contentMargins(.top, 0, for: .scrollContent)
            .contentMargins(.bottom, 108, for: .scrollContent)
            .tint(Color.seaGlass)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
            .decimalKeyboardDoneButton()
            .onAppear { healthKitService.refreshAuthorizationStatus() }
            .sheet(isPresented: $showGoalSheet) {
                CalorieGoalDetailSheet(settings: currentSettings)
            }
            .sheet(isPresented: $showDeleteConfirmation, onDismiss: {
                if deleteDoubleConfirmRequested {
                    deleteDoubleConfirmRequested = false
                    showDeleteDoubleConfirmation = true
                }
            }) {
                ConfirmSheet(
                    title: "Alle Daten löschen?",
                    message: "Diese Aktion kann nicht rückgängig gemacht werden.",
                    actions: [
                        .init(label: "Weiter", role: .destructive) {
                            deleteDoubleConfirmRequested = true
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
            .sheet(isPresented: $showDeleteDoubleConfirmation) {
                ConfirmSheet(
                    title: "Wirklich alle Daten löschen?",
                    message: nil,
                    actions: [
                        .init(label: "Unwiderruflich löschen", role: .destructive) {
                            wipeAllUserData()
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
        }
    }

    private func wipeAllUserData() {
        // Delete every user-data table on demand instead of holding 6 unbounded @Query arrays.
        ((try? modelContext.fetch(FetchDescriptor<LogEntry>())) ?? []).forEach { modelContext.delete($0) }
        ((try? modelContext.fetch(FetchDescriptor<WeightEntry>())) ?? []).forEach { modelContext.delete($0) }
        ((try? modelContext.fetch(FetchDescriptor<FoodItem>())) ?? []).forEach { modelContext.delete($0) }
        ((try? modelContext.fetch(FetchDescriptor<WaterEntry>())) ?? []).forEach { modelContext.delete($0) }
        ((try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? []).forEach { modelContext.delete($0) }
        ((try? modelContext.fetch(FetchDescriptor<RecipeIngredient>())) ?? []).forEach { modelContext.delete($0) }
        ((try? modelContext.fetch(FetchDescriptor<WeeklyCheckin>())) ?? []).forEach { modelContext.delete($0) }

        // Reset adaptive & sync metadata so no orphaned adaptive state survives with zero data.
        currentSettings.adaptiveModeEnabled = false
        currentSettings.initialTDEE = nil
        currentSettings.tdeeSourceRaw = nil
        currentSettings.tdeeLastRecalibratedAt = nil
        currentSettings.targetWeightKg = nil
        currentSettings.adaptiveBannerDismissedAt = nil
        currentSettings.healthKitLastSync = nil
        currentSettings.hasSeenOnboarding = true
        try? modelContext.save()

        // Clear UserDefaults, App Group outbox, and fasting state.
        for key in [
            IncompleteDays.storageKey,
            DismissedHealthWeights.storageKey,
            BackupService.dismissedCombosKey,
            FoodEmoji.overridesKey,
        ] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        WaterOutboxStore.shared.clearAll()
        FastingStore.shared.resetAll()
        workoutService.invalidateSummaryCache()
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: currentSettings)

        let wantsLogging = currentSettings.wantsLoggingReminder
        let loggingHour = currentSettings.loggingReminderHour
        let wantsCheckin = currentSettings.wantsCheckinReminder
        Task {
            await healthKitService.deleteAllAppSamples()
            await WeeklyRecap.reschedule(content: nil)
            await NotificationScheduler.applyCurrentSettings(
                wantsLoggingReminder: wantsLogging,
                loggingHour: loggingHour,
                wantsCheckinReminder: wantsCheckin,
                adaptiveModeEnabled: false
            )
        }
    }

}

struct OptionalGoalRow: View {
    let macro: Macro
    let label: String
    let unit: String
    @Binding var value: Double?
    @State private var text: String = ""

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(macro.pair.bg)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 60)
                .onChange(of: text) { _, newText in
                    let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        value = nil
                    } else if let parsed = Double(trimmed.replacingOccurrences(of: ",", with: ".")),
                              parsed.isFinite && parsed > 0 {
                        value = parsed
                    } else {
                        value = nil
                    }
                }
            Text(unit)
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
        }
        .onAppear {
            text = value.map { String(Int($0.rounded())) } ?? ""
        }
        .onChange(of: value) { _, newValue in
            let formatted = newValue.map { String(Int($0.rounded())) } ?? ""
            if text != formatted {
                text = formatted
            }
        }
    }
}
