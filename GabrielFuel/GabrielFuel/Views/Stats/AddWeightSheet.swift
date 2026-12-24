import SwiftUI
import SwiftData

struct AddWeightSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @Query private var allWeights: [WeightEntry]

    /// When non-nil the sheet edits this existing entry in place instead of
    /// creating a new one. Drives the title and the save path (direct mutation
    /// vs. same-day upsert).
    let editing: WeightEntry?

    @State private var weightText: String = ""
    @State private var note: String = ""
    @State private var date: Date = Date()
    @State private var didPrefill = false
    @State private var saveError: String?

    init(editing: WeightEntry? = nil) {
        self.editing = editing
    }

    private var isEditing: Bool { editing != nil }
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
                    Text(isEditing ? "Eintrag bearbeiten" : "Neuer Eintrag")
                        .font(.appTitle)
                        .foregroundStyle(Color.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)

                Form {
                    Section("Gewicht") {
                        HStack {
                            TextField("0,0", text: $weightText)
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
                        if isEditing {
                            // Editing changes a day's measurement, not which day it
                            // belongs to — keeping the date fixed sidesteps same-day
                            // collisions (two entries fighting for one day).
                            HStack {
                                Text(date.formatted(.dateTime.day().month(.wide).year()))
                                    .foregroundStyle(Color.textSecondary)
                                Spacer()
                            }
                        } else {
                            // Audit fix P-5: prevent future-dated weight entries so they
                            // don't pollute `latest` / trend calculations.
                            DatePicker("Datum", selection: $date, in: ...Date(), displayedComponents: .date)
                                .labelsHidden()
                        }
                    }
                    Section("Notiz (optional)") {
                        TextField("z.B. nach dem Urlaub", text: $note)
                            .font(.appBody)
                    }
                }
            }
            .themedForm()
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
            .decimalKeyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { save() }
                    .font(.appHeadline)
                    .foregroundStyle(isValid ? Color.seaGlass : Color.textTertiary)
                    .disabled(!isValid)
                }
            }
            .onAppear {
                guard !didPrefill else { return }
                didPrefill = true
                if let editing {
                    weightText = String(german: "%.1f", editing.weight)
                    note = editing.note ?? ""
                    date = editing.date
                }
            }
            .alert("Gewicht konnte nicht gespeichert werden", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "Bitte versuche es erneut.")
            }
        }
    }

    private func save() {
        guard let v = Double(weightText.replacingOccurrences(of: ",", with: ".")) else { return }
        let trimmedNote = note.isEmpty ? nil : note

        let entryId: UUID
        let entryDate: Date
        if let editing {
            // Edit-in-place: mutate the existing entry (date stays fixed).
            editing.weight = v
            editing.note = trimmedNote
            entryId = editing.id
            entryDate = editing.date
        } else {
            // Same-day upsert: updates today's entry if one exists instead of
            // inserting a duplicate (the bug this sheet previously had).
            let result = WeightEntryStore.upsert(
                weight: v, note: trimmedNote, date: date,
                in: modelContext, existing: allWeights
            )
            entryId = result.entry.id
            entryDate = result.entry.date
        }

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            saveError = error.localizedDescription
            return
        }
        let shouldWrite = syncEnabled
        let rootedSettings = shouldWrite ? modelContext.ensuredUserSettings(from: settings) : nil
        Task {
            // Delete any prior HealthKit sample for this entry UUID first so edits/upserts never duplicate.
            await healthKitService.deleteWeightSamples(externalId: entryId)
            guard shouldWrite else { return }
            let ok = await healthKitService.mirrorWeight(v, date: entryDate, externalId: entryId)
            if ok {
                await MainActor.run { rootedSettings?.healthKitLastSync = Date() }
            }
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismiss()
    }
}
