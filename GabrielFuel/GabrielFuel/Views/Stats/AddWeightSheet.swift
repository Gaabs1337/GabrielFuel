import SwiftUI
import SwiftData

struct AddWeightSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var weightText: String = ""
    @State private var note: String = ""
    @State private var date: Date = Date()

    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    private var isValid: Bool {
        guard let v = Double(weightText.replacingOccurrences(of: ",", with: ".")) else { return false }
        // Audit fix M-5: clamp matches WeightChartView.adjustWeight bounds (30–300 kg)
        // so free-text input can't bypass the physical range enforced by the stepper.
        return v >= 30.0 && v <= 300.0
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Hero header
                VStack(spacing: 4) {
                    Text("GEWICHT")
                        .font(.appPill).tracking(1.5)
                        .foregroundStyle(Color.seaGlass)
                    Text("Neuer Eintrag")
                        .font(.appTitle)
                        .foregroundStyle(Color.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)

                Form {
                    Section("Gewicht") {
                        HStack {
                            TextField("0.0", text: $weightText)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 42, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.textPrimary)
                                .multilineTextAlignment(.center)
                            Text("kg")
                                .font(.appTitle)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    Section("Datum") {
                        // Audit fix P-5: prevent future-dated weight entries so they
                        // don't pollute `latest` / trend calculations.
                        DatePicker("Datum", selection: $date, in: ...Date(), displayedComponents: .date)
                            .labelsHidden()
                    }
                    Section("Notiz (optional)") {
                        TextField("z.B. nach dem Urlaub", text: $note)
                            .font(.appBody)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        guard let v = Double(weightText.replacingOccurrences(of: ",", with: ".")) else { return }
                        let entry = WeightEntry(weight: v, date: date, note: note.isEmpty ? nil : note)
                        modelContext.insert(entry)
                        if syncEnabled {
                            let entryId = entry.id
                            // Audit fix I-1: capture rooted settings before the Task so the
                            // post-write mutation can't silently no-op on first-session installs.
                            let rootedSettings = modelContext.ensuredUserSettings(from: settings)
                            Task {
                                try? await healthKitService.writeWeight(v, date: date, externalId: entryId)
                                await MainActor.run { rootedSettings.healthKitLastSync = Date() }
                            }
                        }
                        dismiss()
                    }
                    .font(.appHeadline)
                    .foregroundStyle(isValid ? Color.seaGlass : Color.textTertiary)
                    .disabled(!isValid)
                }
            }
        }
    }
}
