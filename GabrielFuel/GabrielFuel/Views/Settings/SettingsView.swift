import SwiftUI
import SwiftData

struct SettingsView: View {
    @AppStorage("fastingCardVisible") private var fastingCardVisible = true
    @Environment(\.modelContext) private var modelContext
    @Query private var settings: [UserSettings]
    @Query private var allEntries: [LogEntry]
    @Query private var allWeightEntries: [WeightEntry]
    @Query private var allFoodItems: [FoodItem]
    @Query private var allWaterEntries: [WaterEntry]
    @Query private var allRecipes: [Recipe]
    @Query private var allWeeklyCheckins: [WeeklyCheckin]
    @EnvironmentObject private var healthKitService: HealthKitService
    @State private var showDeleteConfirmation = false
    @State private var showDeleteDoubleConfirmation = false
    @State private var syncStatus: String = ""
    @State private var showGoalSheet = false

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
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
                                if currentSettings.adaptiveModeEnabled {
                                    Text("Kalorienziel").font(.appHeadline).foregroundStyle(Color.textPrimary)
                                    Text("\(Int(currentSettings.dailyCalorieGoal).formatted()) · Adaptiv")
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textTertiary)
                                } else {
                                    Text("Tägliches Kalorienziel").font(.appHeadline).foregroundStyle(Color.textPrimary)
                                    Text("\(Int(currentSettings.dailyCalorieGoal).formatted()) kcal")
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
                }

                Section("Makro-Ziele (optional)") {
                    OptionalGoalRow(macro: .protein, label: "Protein", unit: "g", value: Binding(
                        get: { currentSettings.proteinGoal },
                        set: { currentSettings.proteinGoal = $0 }
                    ))
                    OptionalGoalRow(macro: .carbs, label: "Kohlenhydrate", unit: "g", value: Binding(
                        get: { currentSettings.carbsGoal },
                        set: { currentSettings.carbsGoal = $0 }
                    ))
                    OptionalGoalRow(macro: .fat, label: "Fett", unit: "g", value: Binding(
                        get: { currentSettings.fatGoal },
                        set: { currentSettings.fatGoal = $0 }
                    ))
                }

                Section("Einheit") {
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
                                                    syncStatus = healthKitService.dietaryWriteDenied
                                                        ? "" // persistent warning row below takes over
                                                        : "Verbunden"
                                                    StepWidgetSync.shared.start()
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
                        item: CSVExporter.exportLogEntries(allEntries),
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
                        item: CSVExporter.exportWeightEntries(allWeightEntries),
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
            .contentMargins(.top, 0, for: .scrollContent)
            .tint(Color.seaGlass)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
            .onAppear { healthKitService.refreshAuthorizationStatus() }
            .sheet(isPresented: $showGoalSheet) {
                CalorieGoalDetailSheet(settings: currentSettings)
            }
            .sheet(isPresented: $showDeleteConfirmation) {
                ConfirmSheet(
                    title: "Alle Daten löschen?",
                    message: "Diese Aktion kann nicht rückgängig gemacht werden.",
                    actions: [
                        .init(label: "Weiter", role: .destructive) {
                            showDeleteDoubleConfirmation = true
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
                            // Audit fix M-4: "Alle Daten" now covers every user-data table —
                            // previously only LogEntry / WeightEntry / FoodItem were wiped,
                            // leaving water log, saved recipes, and weekly-check-in audit trail.
                            allEntries.forEach { modelContext.delete($0) }
                            allWeightEntries.forEach { modelContext.delete($0) }
                            allFoodItems.forEach { modelContext.delete($0) }
                            allWaterEntries.forEach { modelContext.delete($0) }
                            allRecipes.forEach { modelContext.delete($0) }
                            allWeeklyCheckins.forEach { modelContext.delete($0) }
                            // Mirror the wipe into Apple Health BEFORE the entry UUIDs are
                            // unrecoverable — otherwise every mirrored meal/weighing stays in
                            // Health forever as an unmatchable phantom. Unconditional (not
                            // gated on the sync toggle): the samples exist regardless of the
                            // flag's current state, and HK only deletes this app's own writes.
                            Task {
                                await healthKitService.deleteAllAppSamples()
                            }
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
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
                .frame(width: 60)
                .onChange(of: text) { value = Double(text) }
            Text(unit)
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
        }
        .onAppear {
            text = value.map { String(Int($0)) } ?? ""
        }
    }
}
