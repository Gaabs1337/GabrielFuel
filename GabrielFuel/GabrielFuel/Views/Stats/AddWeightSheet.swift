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
        return v > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Gewicht") {
                    HStack {
                        TextField("0.0", text: $weightText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 42, weight: .bold, design: .rounded))
                            .multilineTextAlignment(.center)
                        Text("kg").font(.title2).foregroundStyle(.secondary)
                    }
                }
                Section("Datum") {
                    DatePicker("Datum", selection: $date, displayedComponents: .date)
                        .labelsHidden()
                }
                Section("Notiz (optional)") {
                    TextField("z.B. nach dem Urlaub", text: $note)
                }
            }
            .navigationTitle("Gewicht eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        guard let v = Double(weightText.replacingOccurrences(of: ",", with: ".")) else { return }
                        let entry = WeightEntry(weight: v, date: date, note: note.isEmpty ? nil : note)
                        modelContext.insert(entry)
                        if syncEnabled {
                            let entryId = entry.id
                            Task {
                                try? await healthKitService.writeWeight(v, date: date, externalId: entryId)
                                await MainActor.run { settings.first?.healthKitLastSync = Date() }
                            }
                        }
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}
