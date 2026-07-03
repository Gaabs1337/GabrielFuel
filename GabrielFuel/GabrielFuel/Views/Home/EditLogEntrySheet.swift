import SwiftUI
import SwiftData

/// Sheet for editing an existing LogEntry. User can adjust servings (which proportionally
/// rescales calories/macros if the entry has a foodItem reference) or calories directly
/// (for Quick-Add entries without a foodItem). Save updates the entry in place; cancel
/// reverts to the original.
struct EditLogEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    let entry: LogEntry

    // Editable state, initialized from entry on appear
    @State private var foodName: String = ""
    @State private var servings: Double = 1.0
    @State private var servingLabel: String? = nil
    @State private var selection = PortionSelection(optionIndex: 0, quantity: 1)
    @State private var calories: Double = 0
    @State private var protein: Double? = nil
    @State private var carbs: Double? = nil
    @State private var fat: Double? = nil
    @State private var initialized = false
    @State private var showDeleteConfirm = false

    private var hasFoodItem: Bool { entry.foodItem != nil }
    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section("Lebensmittel") {
                    if hasFoodItem {
                        // Read-only — name is locked when there's a foodItem reference
                        HStack {
                            Text(foodName)
                            Spacer()
                            Text("aus Datenbank").font(.appCaption).foregroundStyle(Color.textTertiary)
                        }
                    } else {
                        TextField("Name", text: $foodName)
                    }
                }

                if hasFoodItem, let foodItem = entry.foodItem {
                    Section("Menge") {
                        let source = PortionSource(foodItem: foodItem)
                        PortionPickerCard(
                            source: source,
                            selection: $selection,
                            autoFocus: false
                        )
                        .onChange(of: selection) { _, newSelection in
                            // Recompute totals from the per-100 base whenever the
                            // unit or quantity changes.
                            let opt = source.option(at: newSelection.optionIndex)
                            let t = source.totals(grams: opt.gramEquivalent * newSelection.quantity)
                            calories = t.kcal
                            protein = t.protein
                            carbs = t.carbs
                            fat = t.fat
                            servings = newSelection.quantity
                            servingLabel = opt.name
                        }
                    }
                } else {
                    // Quick-Add: edit calories directly
                    Section("Kalorien") {
                        HStack {
                            TextField("kcal", value: $calories, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                            Text("kcal").foregroundStyle(Color.textSecondary)
                        }
                    }
                }

                if protein != nil || carbs != nil || fat != nil {
                    Section("Makros") {
                        macroRow(.protein, value: protein)
                        macroRow(.carbs,   value: carbs)
                        macroRow(.fat,     value: fat)
                    }
                }

                // Destructive action lives at the bottom of the Form so users who
                // tapped through to edit can delete from the same surface — the
                // swipe-to-delete on the row was the only path before and not
                // discoverable enough.
                Section {
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        HStack {
                            Image(systemName: "trash")
                            Text("Eintrag löschen")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Eintrag bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        save()
                        dismiss()
                    }
                    .disabled(calories <= 0 || foodName.isEmpty)
                }
            }
            .confirmationDialog(
                "Eintrag wirklich löschen?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Löschen", role: .destructive) {
                    deleteEntry()
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("\"\(foodName)\" wird aus diesem Tag entfernt.")
            }
            .onAppear {
                guard !initialized else { return }
                foodName = entry.foodName
                servings = entry.servings
                servingLabel = entry.servingLabel
                calories = entry.calories
                protein = entry.protein
                carbs = entry.carbs
                fat = entry.fat
                // Seed the picker selection: match the stored servingLabel to a serving
                // option (else fall back to the default), quantity from `entry.servings`.
                if let foodItem = entry.foodItem {
                    let source = PortionSource(foodItem: foodItem)
                    let matchedIndex = entry.servingLabel.flatMap { label in
                        source.servingOptions.firstIndex { $0.name == label }
                    } ?? source.defaultServingIndex
                    selection = PortionSelection(optionIndex: matchedIndex, quantity: entry.servings)
                }
                initialized = true
            }
        }
    }

    @ViewBuilder
    private func macroRow(_ macro: Macro, value: Double?) -> some View {
        if let v = value {
            HStack {
                Circle().fill(macro.pair.fg).frame(width: 8, height: 8)
                Text(macro.label).foregroundStyle(Color.textPrimary)
                Spacer()
                Text(String(format: "%.1f g", v)).font(.appNumericSm).foregroundStyle(Color.textSecondary)
            }
        }
    }

    private func save() {
        let oldCalories = entry.calories
        let oldProtein = entry.protein
        let oldCarbs = entry.carbs
        let oldFat = entry.fat
        let entryDate = entry.date

        entry.foodName = foodName
        entry.servings = servings
        entry.servingLabel = servingLabel
        entry.calories = calories
        entry.protein = protein
        entry.carbs = carbs
        entry.fat = fat
        // Persist before mirroring — see FoodLogger: HK writes fire immediately,
        // autosave-only persistence left a crash window with HK/store drift.
        try? modelContext.save()

        // Mirror to HealthKit if enabled. Audit fix C-2: writing a negative delta would crash
        // HK's `store.save()` (HKQuantity rejects negative kcal/macros) and `try?` silently
        // swallowed the error, causing HK totals to drift higher than the app's. Instead, for
        // any edit we delete the prior samples tagged with this entry's externalUUID and write
        // the new positive totals fresh. This matches the swipe-to-delete path in HomeView.
        let macrosChanged =
            abs((protein ?? 0) - (oldProtein ?? 0)) > 0.1 ||
            abs((carbs   ?? 0) - (oldCarbs   ?? 0)) > 0.1 ||
            abs((fat     ?? 0) - (oldFat     ?? 0)) > 0.1
        let kcalChanged = abs(calories - oldCalories) > 0.5

        if kcalChanged || macrosChanged {
            let entryId = entry.id
            let newKcal = calories
            let newProtein = protein
            let newCarbs = carbs
            let newFat = fat
            let syncEnabled = self.syncEnabled
            let sampleDate = HealthKitService.sampleDate(forDay: entryDate)
            let rootedSettings = modelContext.ensuredUserSettings(from: settings)
            Task {
                // Step 1 runs even with sync OFF: an entry mirrored while sync was
                // ON would otherwise keep its now-wrong values in Health forever
                // (better absent than wrong). Best-effort no-op if never mirrored.
                await healthKitService.deleteLogEntrySamples(externalId: entryId)
                // Step 2 (write fresh, always positive) stays gated: sync OFF means
                // no NEW writes to Health. lastSync only bumps on success so
                // Settings can't claim a sync HK rejected.
                guard syncEnabled else { return }
                let ok = await healthKitService.mirrorDietary(
                    calories: newKcal, protein: newProtein, carbs: newCarbs, fat: newFat,
                    date: sampleDate, externalId: entryId
                )
                if ok {
                    await MainActor.run { rootedSettings.healthKitLastSync = Date() }
                }
            }
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Mirrors the swipe-to-delete path in HomeView: removes the SwiftData record and
    /// clears the matching HealthKit samples tagged with this entry's UUID. Failure
    /// to delete from HK is non-fatal — the local record is still removed.
    private func deleteEntry() {
        let entryId = entry.id
        modelContext.delete(entry)
        try? modelContext.save()
        // Unconditional (see HomeView.commitDelete): an entry mirrored while sync
        // was ON must be cleaned up even after the user toggles sync OFF — Health
        // would otherwise keep a phantom meal forever. Best-effort no-op when the
        // entry was never mirrored.
        Task {
            await healthKitService.deleteLogEntrySamples(externalId: entryId)
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}
