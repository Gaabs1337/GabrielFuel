import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var settings: [UserSettings]
    @Query private var allEntries: [LogEntry]
    @Query private var allWeightEntries: [WeightEntry]
    @Query private var allFoodItems: [FoodItem]
    @EnvironmentObject private var healthKitService: HealthKitService
    @State private var showDeleteConfirmation = false
    @State private var showDeleteDoubleConfirmation = false
    @State private var syncStatus: String = ""
    @State private var showGoalSheet = false

    private var currentSettings: UserSettings {
        if let s = settings.first { return s }
        let s = UserSettings()
        modelContext.insert(s)
        return s
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tagesziel") {
                    Button(action: { showGoalSheet = true }) {
                        HStack {
                            if currentSettings.adaptiveModeEnabled {
                                Text("Kalorienziel")
                                Spacer()
                                Text("\(Int(currentSettings.dailyCalorieGoal)) · Adaptiv")
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Tägliches Kalorienziel")
                                Spacer()
                                Text("\(Int(currentSettings.dailyCalorieGoal)) kcal")
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }

                Section("Makro-Ziele (optional)") {
                    OptionalGoalRow(label: "Protein", unit: "g", value: Binding(
                        get: { currentSettings.proteinGoal },
                        set: { currentSettings.proteinGoal = $0 }
                    ))
                    OptionalGoalRow(label: "Kohlenhydrate", unit: "g", value: Binding(
                        get: { currentSettings.carbsGoal },
                        set: { currentSettings.carbsGoal = $0 }
                    ))
                    OptionalGoalRow(label: "Fett", unit: "g", value: Binding(
                        get: { currentSettings.fatGoal },
                        set: { currentSettings.fatGoal = $0 }
                    ))
                }

                Section("Einheit") {
                    Toggle("Kilojoule anzeigen", isOn: Binding(
                        get: { currentSettings.useKilojoules },
                        set: { currentSettings.useKilojoules = $0 }
                    ))
                }

                if healthKitService.isAvailable {
                    Section("Apple Health") {
                        Toggle("Apple Health Sync", isOn: Binding(
                            get: { currentSettings.healthKitSyncEnabled },
                            set: { newValue in
                                currentSettings.healthKitSyncEnabled = newValue
                                if newValue {
                                    Task {
                                        do {
                                            try await healthKitService.requestAuthorization()
                                            await MainActor.run {
                                                syncStatus = "Verbunden"
                                            }
                                        } catch {
                                            await MainActor.run {
                                                currentSettings.healthKitSyncEnabled = false
                                                syncStatus = "Berechtigung abgelehnt"
                                            }
                                        }
                                    }
                                }
                            }
                        ))
                        if !syncStatus.isEmpty {
                            Text(syncStatus).font(.caption).foregroundStyle(.secondary)
                        }
                        if let lastSync = currentSettings.healthKitLastSync {
                            Text("Letzter Sync: \(lastSync.formatted(.dateTime.day().month().hour().minute()))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Benachrichtigungen") {
                    NavigationLink {
                        NotificationSettingsView(settings: currentSettings)
                    } label: {
                        HStack {
                            Image(systemName: "bell.fill")
                                .foregroundStyle(.blue)
                            Text("Erinnerungen")
                            Spacer()
                            if currentSettings.wantsLoggingReminder {
                                Text("Täglich \(String(format: "%02d:00", currentSettings.loggingReminderHour ?? 19))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Aus").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }

                Section("Export") {
                    ShareLink(
                        item: CSVExporter.exportLogEntries(allEntries),
                        preview: SharePreview("Mahlzeiten Export")
                    ) {
                        Label("Mahlzeiten als CSV exportieren", systemImage: "square.and.arrow.up")
                    }
                    ShareLink(
                        item: CSVExporter.exportWeightEntries(allWeightEntries),
                        preview: SharePreview("Gewicht Export")
                    ) {
                        Label("Gewicht als CSV exportieren", systemImage: "square.and.arrow.up")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("Alle Daten löschen")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Einstellungen")
            .sheet(isPresented: $showGoalSheet) {
                CalorieGoalDetailSheet(settings: currentSettings)
            }
            .confirmationDialog("Alle Daten löschen?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("Weiter", role: .destructive) { showDeleteDoubleConfirmation = true }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Diese Aktion kann nicht rückgängig gemacht werden.")
            }
            .confirmationDialog("Wirklich alle Daten löschen?", isPresented: $showDeleteDoubleConfirmation, titleVisibility: .visible) {
                Button("Unwiderruflich löschen", role: .destructive) {
                    allEntries.forEach { modelContext.delete($0) }
                    allWeightEntries.forEach { modelContext.delete($0) }
                    allFoodItems.forEach { modelContext.delete($0) }
                }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }
}

struct OptionalGoalRow: View {
    let label: String
    let unit: String
    @Binding var value: Double?
    @State private var text: String = ""

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 60)
                .onChange(of: text) { value = Double(text) }
            Text(unit).foregroundStyle(.secondary)
        }
        .onAppear {
            text = value.map { String(Int($0)) } ?? ""
        }
    }
}
