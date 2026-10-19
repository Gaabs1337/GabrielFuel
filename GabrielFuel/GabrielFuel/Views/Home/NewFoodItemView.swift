import SwiftUI
import SwiftData

/// Editable serving-option list shared by NewFoodItemView and FoodItemDetailView.
/// The base unit (g/ml, gramEquivalent 1) is implicit and not shown here — this
/// edits only the *named* servings beyond the base. A checkmark marks which named
/// serving is the default (nil ⇒ the base unit is the default).
struct ServingOptionEditor: View {
    let baseUnit: String
    /// Named servings only (base unit excluded). gramEquivalent is the exact grams/ml.
    @Binding var servingOptions: [ServingOption]
    /// Index into `servingOptions` marked as default; nil ⇒ base unit is default.
    @Binding var defaultNamedIndex: Int?

    /// Preset unit names offered by "+ Einheit".
    private let presets = ["Portion", "Stück", "Glas", "Tasse", "EL", "TL", "Handvoll"]

    var body: some View {
        Section("Einheiten") {
            HStack {
                Text(baseUnit)
                    .font(.appBody).foregroundStyle(Color.textPrimary)
                Spacer()
                Text("Basis (1 \(baseUnit))")
                    .font(.appCaption).foregroundStyle(Color.textTertiary)
                defaultMarker(isDefault: defaultNamedIndex == nil) {
                    defaultNamedIndex = nil
                }
            }

            ForEach(servingOptions.indices, id: \.self) { i in
                HStack {
                    TextField("Einheit", text: Binding(
                        get: { servingOptions[i].name },
                        set: { servingOptions[i].name = $0 }
                    ))
                    .font(.appBody).foregroundStyle(Color.textPrimary)
                    Spacer()
                    TextField("Gramm", value: Binding(
                        get: { servingOptions[i].gramEquivalent },
                        set: { servingOptions[i].gramEquivalent = $0 }
                    ), format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
                    .font(.appNumericSm).foregroundStyle(Color.textPrimary)
                    Text(baseUnit)
                        .font(.appCaption).foregroundStyle(Color.textSecondary)
                    defaultMarker(isDefault: defaultNamedIndex == i) {
                        defaultNamedIndex = i
                    }
                }
            }
            .onDelete { offsets in
                deleteOptions(at: offsets)
            }

            Menu {
                ForEach(presets, id: \.self) { preset in
                    Button(preset) { addOption(named: preset) }
                }
            } label: {
                Label("Einheit hinzufügen", systemImage: "plus.circle")
                    .foregroundStyle(Color.seaGlass)
            }
        }
    }

    @ViewBuilder
    private func defaultMarker(isDefault: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isDefault ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isDefault ? Color.seaGlass : Color.textTertiary)
        }
        .buttonStyle(.plain)
    }

    private func addOption(named name: String) {
        servingOptions.append(ServingOption(name: name, gramEquivalent: 0))
        // First added named serving becomes the default for convenience.
        if defaultNamedIndex == nil { defaultNamedIndex = servingOptions.count - 1 }
    }

    private func deleteOptions(at offsets: IndexSet) {
        // Resolve which option is currently default before mutating.
        let currentDefault = defaultNamedIndex
        servingOptions.remove(atOffsets: offsets)
        if let d = currentDefault {
            if offsets.contains(d) {
                defaultNamedIndex = servingOptions.isEmpty ? nil : 0
            } else {
                // Shift default index down by the number of removed entries before it.
                let removedBefore = offsets.filter { $0 < d }.count
                defaultNamedIndex = d - removedBefore
            }
        }
    }
}

struct NewFoodItemView: View {
    let onCreate: (FoodItem) -> Void
    let initialBarcode: String?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var caloriesPer100Text: String = ""
    @State private var baseUnit: String = "g"
    @State private var proteinPer100Text: String = ""
    @State private var carbsPer100Text: String = ""
    @State private var fatPer100Text: String = ""
    @State private var sugarPer100Text: String = ""
    @State private var fiberPer100Text: String = ""
    @State private var saltPer100Text: String = ""
    @State private var servingOptions: [ServingOption] = []
    @State private var defaultNamedIndex: Int? = nil
    @State private var persistenceError: String?

    init(
        initialName: String = "",
        initialBarcode: String? = nil,
        onCreate: @escaping (FoodItem) -> Void
    ) {
        self.onCreate = onCreate
        self.initialBarcode = initialBarcode
        self._name = State(initialValue: initialName)
    }

    /// Parses a decimal-pad string, tolerating the German "," separator. On a
    /// German locale the decimal pad emits ","; plain `Double("1,5")` is nil, so
    /// "Speichern" would stay disabled (kcal) or macros would be silently dropped.
    private func parseDecimal(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }

    private var isValid: Bool {
        let optionalTexts = [proteinPer100Text, carbsPer100Text, fatPer100Text,
                             sugarPer100Text, fiberPer100Text, saltPer100Text]
        guard let calories = parseDecimal(caloriesPer100Text) else { return false }
        let sugar = parseDecimal(sugarPer100Text)
        let carbs = parseDecimal(carbsPer100Text)
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && calories.isFinite && calories > 0
            && optionalTexts.allSatisfy { text in
                text.isEmpty || parseDecimal(text).map { $0.isFinite && $0 >= 0 && $0 <= 100 } == true
            }
            && (sugar.map { value in carbs.map { value <= $0 } ?? true } ?? true)
            && servingOptions.allSatisfy { $0.gramEquivalent.isFinite && $0.gramEquivalent > 0 }
    }

    /// Index into the final `servingOptions` (base auto-prepended at 0) to mark default.
    private var chosenDefaultIndex: Int {
        guard let named = defaultNamedIndex else { return 0 }
        return named + 1  // +1 for the auto-prepended base unit
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Pflichtangaben") {
                    TextField("Name", text: $name)
                    Picker("Basiseinheit", selection: $baseUnit) {
                        Text("g").tag("g")
                        Text("ml").tag("ml")
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        TextField("Kalorien pro 100 \(baseUnit)", text: $caloriesPer100Text)
                            .keyboardType(.decimalPad)
                        Text("kcal").foregroundStyle(Color.textSecondary)
                    }
                }
                Section("Makros pro 100 \(baseUnit) (optional)") {
                    HStack {
                        TextField("Protein", text: $proteinPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Kohlenhydrate", text: $carbsPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Fett", text: $fatPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                }
                Section("Weitere Nährwerte pro 100 \(baseUnit) (optional)") {
                    HStack {
                        TextField("Zucker", text: $sugarPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Ballaststoffe", text: $fiberPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Salz", text: $saltPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                }
                ServingOptionEditor(
                    baseUnit: baseUnit,
                    servingOptions: $servingOptions,
                    defaultNamedIndex: $defaultNamedIndex
                )
            }
            .navigationTitle("Neues Lebensmittel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        guard isValid else { return }
                        let item = FoodItem(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            caloriesPer100: parseDecimal(caloriesPer100Text) ?? 0,
                            baseUnit: baseUnit,
                            proteinPer100: parseDecimal(proteinPer100Text),
                            carbsPer100: parseDecimal(carbsPer100Text),
                            fatPer100: parseDecimal(fatPer100Text),
                            sugarPer100: parseDecimal(sugarPer100Text),
                            fiberPer100: parseDecimal(fiberPer100Text),
                            saltPer100: parseDecimal(saltPer100Text),
                            servingOptions: servingOptions,   // base unit auto-prepended by FoodItem.init
                            defaultServingIndex: chosenDefaultIndex,
                            barcode: initialBarcode,
                            source: .manual
                        )
                        modelContext.insert(item)
                        do {
                            try modelContext.save()
                        } catch {
                            modelContext.rollback()
                            persistenceError = error.localizedDescription
                            return
                        }
                        dismiss()
                        onCreate(item)
                    }
                    .disabled(!isValid)
                }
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
}
