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

    // Seeded in init — doing this in onAppear let PortionPickerCard render once
    // with the default 1 g before the real stored amount arrived.
    @State private var foodName: String
    @State private var servings: Double
    @State private var servingLabel: String?
    @State private var selection: PortionSelection
    @State private var calories: Double
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var sugar: Double?
    @State private var fiber: Double?
    @State private var salt: Double?
    @State private var mealType: MealType
    @State private var date: Date
    @State private var pickingEmoji = false
    @State private var showDeleteConfirm = false
    @State private var persistenceError: String?

    init(entry: LogEntry) {
        self.entry = entry
        _foodName = State(initialValue: entry.foodName)
        _mealType = State(initialValue: entry.mealType)
        _date = State(initialValue: entry.date)
        _servings = State(initialValue: entry.servings)
        _servingLabel = State(initialValue: entry.servingLabel)
        _calories = State(initialValue: entry.calories)
        _protein = State(initialValue: entry.protein)
        _carbs = State(initialValue: entry.carbs)
        _fat = State(initialValue: entry.fat)
        _sugar = State(initialValue: entry.sugar)
        _fiber = State(initialValue: entry.fiber)
        _salt = State(initialValue: entry.salt)
        if let item = entry.foodItem {
            let remembered = PortionSource(foodItem: item)
                .selection(forLastServings: entry.servings, label: entry.servingLabel)
            _selection = State(initialValue: PortionSelection(
                optionIndex: remembered.optionIndex,
                quantity: remembered.quantity
            ))
        } else {
            _selection = State(initialValue: PortionSelection(optionIndex: 0, quantity: entry.servings))
        }
    }

    private var hasFoodItem: Bool { entry.foodItem != nil }
    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section("Lebensmittel") {
                    if hasFoodItem {
                        // Read-only — name is locked when there's a foodItem reference
                        HStack(spacing: 12) {
                            emojiButton
                            Text(foodName)
                            Spacer()
                            Text("aus Datenbank").font(.appCaption).foregroundStyle(Color.textTertiary)
                        }
                    } else {
                        HStack(spacing: 12) {
                            emojiButton
                            TextField("Name", text: $foodName)
                        }
                    }
                }

                Section("Mahlzeit & Datum") {
                    MealChipPicker(selection: $mealType)
                        .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                        .accessibilityIdentifier("editEntry.mealPicker")
                    DatePicker(
                        "Datum",
                        selection: $date,
                        in: ...max(Date(), entry.date),
                        displayedComponents: .date
                    )
                    .accessibilityIdentifier("editEntry.datePicker")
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
                            let grams = opt.gramEquivalent * newSelection.quantity
                            let t = source.totals(grams: grams)
                            let m = source.micros(grams: grams)
                            calories = t.kcal
                            protein = t.protein
                            carbs = t.carbs
                            fat = t.fat
                            sugar = m.sugar
                            fiber = m.fiber
                            salt = m.salt
                            servings = newSelection.quantity
                            servingLabel = opt.name
                        }
                    }
                } else {
                    // Quick-Add: edit calories directly
                    Section("Kalorien") {
                        HStack {
                            TextField(Energy.unit, value: Energy.field($calories), format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                            Text(Energy.unit).foregroundStyle(Color.textSecondary)
                        }
                    }
                    .decimalKeyboardDoneButton()
                }

                if protein != nil || carbs != nil || fat != nil {
                    Section("Makros") {
                        macroRow(.protein, value: protein)
                        macroRow(.carbs,   value: carbs)
                        macroRow(.fat,     value: fat)
                    }
                }

                if !Calendar.current.isDateInToday(entry.date) {
                    Section {
                        Button(action: logToday) {
                            Label("Heute mit dieser Menge loggen", systemImage: "arrow.forward.circle.fill")
                                .font(.appHeadline)
                                .foregroundStyle(Color.seaGlass)
                        }
                        .disabled(calories < 0 || foodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } footer: {
                        Text("Du kannst die Menge oben vorher anpassen. Der alte Eintrag bleibt unverändert.")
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
            .themedForm()
            .navigationTitle("Eintrag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        if save() { dismiss() }
                    }
                    .disabled(calories < 0 || foodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog(
                "Eintrag wirklich löschen?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Löschen", role: .destructive) {
                    if deleteEntry() { dismiss() }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("\"\(foodName)\" wird aus diesem Tag entfernt.")
            }
            .alert("Eintrag konnte nicht gespeichert werden", isPresented: Binding(
                get: { persistenceError != nil },
                set: { if !$0 { persistenceError = nil } }
            )) {
                Button("OK", role: .cancel) { persistenceError = nil }
            } message: {
                Text(persistenceError ?? "Bitte versuche es erneut.")
            }
        }
    }

    /// Tap the food picture to choose its emoji.
    private var emojiButton: some View {
        Button { pickingEmoji = true } label: {
            FoodThumbnail(foodName: foodName, mealContext: mealType, size: 38)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Emoji ändern")
        .sheet(isPresented: $pickingEmoji) { FoodEmojiPickerSheet(foodName: foodName) }
    }

    @ViewBuilder
    private func macroRow(_ macro: Macro, value: Double?) -> some View {
        if let v = value {
            HStack {
                Circle().fill(macro.pair.bg).frame(width: 8, height: 8)
                Text(macro.label).foregroundStyle(Color.textPrimary)
                Spacer()
                Text(String(german: "%.1f g", v)).font(.appNumericSm).foregroundStyle(Color.textSecondary)
            }
        }
    }

    private func save() -> Bool {
        let oldCalories = entry.calories
        let oldProtein = entry.protein
        let oldCarbs = entry.carbs
        let oldFat = entry.fat
        let oldDate = entry.date
        let newDay = Calendar.current.startOfDay(for: date)

        entry.foodName = foodName.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.mealType = mealType
        entry.date = newDay
        entry.servings = servings
        entry.servingLabel = servingLabel
        entry.calories = calories
        entry.protein = protein
        entry.carbs = carbs
        entry.fat = fat
        entry.sugar = sugar
        entry.fiber = fiber
        entry.salt = salt
        // Persist before mirroring — see FoodLogger: HK writes fire immediately,
        // autosave-only persistence left a crash window with HK/store drift.
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            persistenceError = error.localizedDescription
            return false
        }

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
        let dateChanged = !Calendar.current.isDate(newDay, inSameDayAs: oldDate)

        let sampleDate = HealthKitService.sampleDate(forDay: newDay, loggedAt: entry.createdAt)
        let rootedSettings = modelContext.ensuredUserSettings(from: settings)
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: rootedSettings)

        if kcalChanged || macrosChanged || dateChanged {
            let entryId = entry.id
            let newKcal = calories
            let newProtein = protein
            let newCarbs = carbs
            let newFat = fat
            let syncEnabled = self.syncEnabled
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
        return true
    }

    /// Reuses a historical log without sending the user back through search.
    /// The amount currently visible in the picker is what lands today; the old
    /// entry is deliberately untouched.
    private func logToday() {
        guard FoodLogger.log(
            foodItem: entry.foodItem,
            foodName: foodName,
            servings: servings,
            servingLabel: servingLabel,
            calories: calories,
            protein: protein,
            carbs: carbs,
            fat: fat,
            sugar: sugar,
            fiber: fiber,
            salt: salt,
            mealType: mealType,
            date: Date(),
            context: modelContext,
            healthKit: healthKitService,
            settings: modelContext.ensuredUserSettings(from: settings)
        ) != nil else {
            persistenceError = "Der Eintrag konnte nicht gespeichert werden."
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }

    /// Mirrors the swipe-to-delete path in HomeView: removes the SwiftData record and
    /// clears the matching HealthKit samples tagged with this entry's UUID. Failure
    /// to delete from HK is non-fatal — the local record is still removed.
    private func deleteEntry() -> Bool {
        let entryId = entry.id
        modelContext.delete(entry)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            persistenceError = error.localizedDescription
            return false
        }
        // Unconditional (see HomeView.commitDelete): an entry mirrored while sync
        // was ON must be cleaned up even after the user toggles sync OFF — Health
        // would otherwise keep a phantom meal forever. Best-effort no-op when the
        // entry was never mirrored.
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings.first)
        Task {
            await healthKitService.deleteLogEntrySamples(externalId: entryId)
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return true
    }
}
