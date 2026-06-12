import SwiftUI
import SwiftData

struct FoodItemDetailView: View {
    @Bindable var item: FoodItem
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false

    // Local serving-editor state: named servings only (base unit excluded).
    // Synced from `item` on appear and written back on "Fertig".
    @State private var namedServings: [ServingOption] = []
    @State private var defaultNamedIndex: Int? = nil
    @State private var initialized = false

    /// Whether at least one macro is set — drives the MacroPill chip row.
    /// Nil macros render as "–" in the chip rather than "0g", so users don't
    /// see false zeros for fields they never typed.
    private var hasMacros: Bool {
        item.proteinPer100 != nil || item.carbsPer100 != nil || item.fatPer100 != nil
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
        !item.name.trimmingCharacters(in: .whitespaces).isEmpty
            && namedServings.allSatisfy { $0.gramEquivalent > 0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $item.name)
                        .font(.appBody)
                        .foregroundStyle(Color.textPrimary)
                }
                Section("Basiseinheit") {
                    Picker("Einheit", selection: $item.baseUnit) {
                        Text("g").tag("g")
                        Text("ml").tag("ml")
                    }
                    .pickerStyle(.segmented)
                }
                Section("Kalorien pro 100 \(item.baseUnit)") {
                    HStack {
                        TextField("Kalorien", value: $item.caloriesPer100, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        Text("kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                Section("Makros pro 100 \(item.baseUnit) (optional)") {
                    OptionalDoubleField(label: "Protein (g)", value: $item.proteinPer100)
                    OptionalDoubleField(label: "Kohlenhydrate (g)", value: $item.carbsPer100)
                    OptionalDoubleField(label: "Fett (g)", value: $item.fatPer100)

                    if hasMacros {
                        HStack(spacing: 8) {
                            MacroPill(macro: .protein, value: macroChipValue(item.proteinPer100))
                            MacroPill(macro: .carbs,   value: macroChipValue(item.carbsPer100))
                            MacroPill(macro: .fat,     value: macroChipValue(item.fatPer100))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .listRowBackground(Color.clear)
                    }
                }
                Section("Weitere Nährwerte pro 100 \(item.baseUnit) (optional)") {
                    OptionalDoubleField(label: "Zucker (g)", value: $item.sugarPer100)
                    OptionalDoubleField(label: "Ballaststoffe (g)", value: $item.fiberPer100)
                    OptionalDoubleField(label: "Salz (g)", value: $item.saltPer100)
                }
                ServingOptionEditor(
                    baseUnit: item.baseUnit,
                    servingOptions: $namedServings,
                    defaultNamedIndex: $defaultNamedIndex
                )
                Section {
                    Toggle("Favorit", isOn: $item.isFavorite)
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
            .navigationTitle("Bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !initialized else { return }
                // Drop the base unit (index 0); the editor handles only named servings.
                namedServings = Array(item.servingOptions.dropFirst())
                let storedDefault = item.defaultServingIndex
                defaultNamedIndex = storedDefault <= 0 ? nil : storedDefault - 1
                initialized = true
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        save()
                        dismiss()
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
                            dismiss()
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
        }
    }

    /// Rebuilds `item.servingOptions` from the editor state (base unit first) and
    /// recomputes the default index, then stamps `updatedAt`.
    private func save() {
        let base = ServingOption(name: item.baseUnit, gramEquivalent: 1)
        item.servingOptions = [base] + namedServings
        if let named = defaultNamedIndex, named >= 0, named < namedServings.count {
            item.defaultServingIndex = named + 1
        } else {
            item.defaultServingIndex = 0
        }
        item.updatedAt = Date()
    }
}

struct OptionalDoubleField: View {
    let label: String
    @Binding var value: Double?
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
                .foregroundStyle(Color.textPrimary)
                .onChange(of: text) {
                    value = Double(text)
                }
        }
        .onAppear {
            text = value.map { String(format: "%.1f", $0) } ?? ""
        }
    }
}
