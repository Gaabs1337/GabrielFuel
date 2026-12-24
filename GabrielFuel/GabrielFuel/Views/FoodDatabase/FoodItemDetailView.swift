import SwiftUI
import SwiftData

struct FoodItemDetailView: View {
    let item: FoodItem
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false

    // Local serving-editor state: named servings only (base unit excluded).
    // Synced from `item` on appear and written back on "Fertig".
    @State private var namedServings: [ServingOption] = []
    @State private var defaultNamedIndex: Int? = nil
    @State private var initialized = false
    @State private var name = ""
    @State private var baseUnit = "g"
    @State private var caloriesPer100 = 0.0
    @State private var proteinPer100: Double?
    @State private var carbsPer100: Double?
    @State private var fatPer100: Double?
    @State private var sugarPer100: Double?
    @State private var fiberPer100: Double?
    @State private var saltPer100: Double?
    @State private var isFavorite = false
    @State private var persistenceError: String?
    @State private var invalidOptionalFields: Set<String> = []

    init(item: FoodItem) {
        self.item = item
        _name = State(initialValue: item.name)
        _baseUnit = State(initialValue: item.baseUnit)
        _caloriesPer100 = State(initialValue: item.caloriesPer100)
        _proteinPer100 = State(initialValue: item.proteinPer100)
        _carbsPer100 = State(initialValue: item.carbsPer100)
        _fatPer100 = State(initialValue: item.fatPer100)
        _sugarPer100 = State(initialValue: item.sugarPer100)
        _fiberPer100 = State(initialValue: item.fiberPer100)
        _saltPer100 = State(initialValue: item.saltPer100)
        _isFavorite = State(initialValue: item.isFavorite)
    }

    /// Whether at least one macro is set — drives the MacroPill chip row.
    /// Nil macros render as "–" in the chip rather than "0g", so users don't
    /// see false zeros for fields they never typed.
    private var hasMacros: Bool {
        proteinPer100 != nil || carbsPer100 != nil || fatPer100 != nil
    }

    private func macroChipValue(_ grams: Double?) -> String {
        guard let g = grams else { return "–" }
        return "\(Int(g))g"
    }

    /// Mirrors NewFoodItemView's validation: a name is required and every named
    /// serving must resolve to a positive gram/ml amount (the base unit is implicit).
    /// Without this guard a user could set a serving's grams to 0 and save a
    /// non-base option that always resolves to 0 grams.
    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && invalidOptionalFields.isEmpty
            && caloriesPer100.isFinite && caloriesPer100 >= 0
            && [proteinPer100, carbsPer100, fatPer100, sugarPer100, fiberPer100, saltPer100]
                .compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 100 }
            && (sugarPer100.map { sugar in carbsPer100.map { sugar <= $0 } ?? true } ?? true)
            && namedServings.allSatisfy {
                !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && $0.gramEquivalent.isFinite && $0.gramEquivalent > 0
            }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Herkunft") {
                    VStack(alignment: .leading, spacing: 4) {
                        let info = SearchResult.local(item).dataInfo
                        Text("\(info.label) · \(info.detail)")
                            .font(.appCaption)
                        if let note = info.note {
                            Text(note).font(.appCaption).foregroundStyle(Color.textSecondary)
                        }
                        if let missing = info.missingNutrients {
                            Text(missing).font(.appCaption).foregroundStyle(Color.warningRed)
                        }
                        if let url = info.sourceURL {
                            Link("Ursprüngliche Quelle öffnen", destination: url).font(.appCaption)
                        }
                    }
                }
                Section("Name") {
                    TextField("Name", text: $name)
                        .font(.appBody)
                        .foregroundStyle(Color.textPrimary)
                }
                Section("Basiseinheit") {
                    Picker("Einheit", selection: $baseUnit) {
                        Text("g").tag("g")
                        Text("ml").tag("ml")
                    }
                    .pickerStyle(.segmented)
                }
                Section("Kalorien pro 100 \(baseUnit)") {
                    HStack {
                        TextField("Kalorien", value: Energy.field($caloriesPer100), format: .number)
                            .keyboardType(.decimalPad)
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        Text(Energy.unit)
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                Section("Makros pro 100 \(baseUnit) (optional)") {
                    OptionalDoubleField(label: "Protein (g)", value: $proteinPer100, invalidFields: $invalidOptionalFields)
                    OptionalDoubleField(label: "Kohlenhydrate (g)", value: $carbsPer100, invalidFields: $invalidOptionalFields)
                    OptionalDoubleField(label: "Fett (g)", value: $fatPer100, invalidFields: $invalidOptionalFields)

                    if hasMacros {
                        HStack(spacing: 8) {
                            MacroPill(macro: .protein, value: macroChipValue(proteinPer100))
                            MacroPill(macro: .carbs,   value: macroChipValue(carbsPer100))
                            MacroPill(macro: .fat,     value: macroChipValue(fatPer100))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .listRowBackground(Color.clear)
                    }
                }
                Section("Weitere Nährwerte pro 100 \(baseUnit) (optional)") {
                    OptionalDoubleField(label: "Zucker (g)", value: $sugarPer100, invalidFields: $invalidOptionalFields)
                    OptionalDoubleField(label: "Ballaststoffe (g)", value: $fiberPer100, invalidFields: $invalidOptionalFields)
                    OptionalDoubleField(label: "Salz (g)", value: $saltPer100, invalidFields: $invalidOptionalFields)
                }
                ServingOptionEditor(
                    baseUnit: baseUnit,
                    servingOptions: $namedServings,
                    defaultNamedIndex: $defaultNamedIndex
                )
                Section {
                    Toggle("Favorit", isOn: $isFavorite)
                        .font(.appBody)
                        .tint(Color.seaGlass)
                }
                Section {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("Lebensmittel löschen")
                                .font(.appHeadline)
                                .foregroundStyle(Color.warningRed)
                            Spacer()
                        }
                    }
                }
            }
            .themedForm()
            .navigationTitle("Bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .decimalKeyboardDoneButton()
            .onAppear {
                guard !initialized else { return }
                name = item.name
                baseUnit = item.baseUnit
                caloriesPer100 = item.caloriesPer100
                proteinPer100 = item.proteinPer100
                carbsPer100 = item.carbsPer100
                fatPer100 = item.fatPer100
                sugarPer100 = item.sugarPer100
                fiberPer100 = item.fiberPer100
                saltPer100 = item.saltPer100
                isFavorite = item.isFavorite
                // Drop the base unit (index 0); the editor handles only named servings.
                namedServings = Array(item.servingOptions.dropFirst())
                let storedDefault = item.defaultServingIndex
                defaultNamedIndex = storedDefault <= 0 ? nil : storedDefault - 1
                initialized = true
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        if save() { dismiss() }
                    }
                    .disabled(!isValid)
                    .foregroundStyle(Color.seaGlass)
                }
            }
            .sheet(isPresented: $showDeleteConfirmation) {
                ConfirmSheet(
                    title: "Löschen?",
                    message: "Dieses Lebensmittel wird aus deiner Datenbank entfernt.",
                    actions: [
                        .init(label: "Löschen", role: .destructive) {
                            modelContext.delete(item)
                            do {
                                try modelContext.save()
                                dismiss()
                            } catch {
                                modelContext.rollback()
                                persistenceError = error.localizedDescription
                            }
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
            .alert("Lebensmittel konnte nicht gespeichert werden", isPresented: Binding(
                get: { persistenceError != nil },
                set: { if !$0 { persistenceError = nil } }
            )) {
                Button("OK", role: .cancel) { persistenceError = nil }
            } message: {
                Text(persistenceError ?? "Bitte versuche es erneut.")
            }
        }
    }

    /// Rebuilds `item.servingOptions` from the editor state (base unit first) and
    /// recomputes the default index, then stamps `updatedAt`.
    private func save() -> Bool {
        let nutritionEdited = item.caloriesPer100 != caloriesPer100
            || item.proteinPer100 != proteinPer100
            || item.carbsPer100 != carbsPer100
            || item.fatPer100 != fatPer100
            || item.sugarPer100 != sugarPer100
            || item.fiberPer100 != fiberPer100
            || item.saltPer100 != saltPer100
        if nutritionEdited && item.source == .openFoodFacts {
            // Protect user-verified nutrition edits from being overwritten by future OFF syncs.
            item.source = .manual
        }
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.baseUnit = baseUnit
        item.caloriesPer100 = caloriesPer100
        item.proteinPer100 = proteinPer100
        item.carbsPer100 = carbsPer100
        item.fatPer100 = fatPer100
        item.sugarPer100 = sugarPer100
        item.fiberPer100 = fiberPer100
        item.saltPer100 = saltPer100
        item.isFavorite = isFavorite
        let base = ServingOption(name: baseUnit, gramEquivalent: 1)
        item.servingOptions = [base] + namedServings
        if let named = defaultNamedIndex, named >= 0, named < namedServings.count {
            item.defaultServingIndex = named + 1
        } else {
            item.defaultServingIndex = 0
        }
        item.updatedAt = Date()
        do {
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            persistenceError = error.localizedDescription
            return false
        }
    }
}

struct OptionalDoubleField: View {
    let label: String
    @Binding var value: Double?
    @Binding var invalidFields: Set<String>
    @State private var text: String = ""

    var body: some View {
        HStack {
            Text(label)
                .font(.appBody)
                .foregroundStyle(Color.textPrimary)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                .font(.appNumericSm)
                .foregroundStyle(invalidFields.contains(label) ? Color.warningRed : Color.textPrimary)
                .onChange(of: text) {
                    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if input.isEmpty {
                        value = nil
                        invalidFields.remove(label)
                    } else if let parsed = Double(input.replacingOccurrences(of: ",", with: ".")),
                              parsed.isFinite, parsed >= 0, parsed <= 100 {
                        value = parsed
                        invalidFields.remove(label)
                    } else {
                        value = nil
                        invalidFields.insert(label)
                    }
                }
        }
        .onAppear {
            text = value.map { $0.formatted(.number.precision(.fractionLength(0...2))) } ?? ""
        }
    }
}
