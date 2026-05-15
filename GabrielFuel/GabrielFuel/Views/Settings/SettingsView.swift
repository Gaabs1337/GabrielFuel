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
                // Hero header section (matches Home pattern)
                Section {
                    VStack(spacing: 4) {
                        Text("EINSTELLUNGEN")
                            .font(.appPill)
                            .tracking(1.5)
                            .foregroundStyle(Color.seaGlass)
                        Text("Konfiguration")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section("Tagesziel") {
                    Button(action: { showGoalSheet = true }) {
                        HStack(spacing: 12) {
                            settingsTile(systemImage: "scalemass.fill", tint: .seaGlass)
                            VStack(alignment: .leading, spacing: 2) {
                                if currentSettings.adaptiveModeEnabled {
                                    Text("Kalorienziel").font(.appHeadline).foregroundStyle(Color.textPrimary)
                                    Text("\(Int(currentSettings.dailyCalorieGoal)) · Adaptiv")
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textTertiary)
                                } else {
                                    Text("Tägliches Kalorienziel").font(.appHeadline).foregroundStyle(Color.textPrimary)
                                    Text("\(Int(currentSettings.dailyCalorieGoal)) kcal")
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
                    HStack(spacing: 12) {
                        settingsTile(systemImage: "flame.fill", tint: .seaGlass)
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
                            settingsTile(systemImage: "heart.fill", tint: .healthKitRed)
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
                            .font(.appHeadline)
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

                Section("Benachrichtigungen") {
                    NavigationLink {
                        NotificationSettingsView(settings: currentSettings)
                    } label: {
                        HStack(spacing: 12) {
                            settingsTile(systemImage: "bell.fill", tint: .seaGlass)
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

                Section("Export") {
                    ShareLink(
                        item: CSVExporter.exportLogEntries(allEntries),
                        preview: SharePreview("Mahlzeiten Export")
                    ) {
                        HStack(spacing: 12) {
                            settingsTile(systemImage: "square.and.arrow.up", tint: .seaGlass)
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
                            settingsTile(systemImage: "square.and.arrow.up", tint: .seaGlass)
                            Text("Gewicht als CSV exportieren")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                        }
                    }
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
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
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

    /// Letter-Tile leading icon for settings rows (GabrielLift pattern).
    /// Gradient-filled rounded square with bold glyph in tint colour.
    private func settingsTile(systemImage: String, tint: Color, size: CGFloat = 32) -> some View {
        ZStack {
            LinearGradient(
                colors: [tint.opacity(0.20), tint.opacity(0.10)],
                startPoint: .top, endPoint: .bottom
            )
            .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            Image(systemName: systemImage)
                .font(.system(size: size * 0.55, weight: .heavy))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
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
