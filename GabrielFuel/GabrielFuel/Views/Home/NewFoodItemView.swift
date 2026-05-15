import SwiftUI
import SwiftData

struct NewFoodItemView: View {
    let onCreate: (FoodItem) -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var caloriesText: String = ""

    init(initialName: String = "", onCreate: @escaping (FoodItem) -> Void) {
        self.onCreate = onCreate
        self._name = State(initialValue: initialName)
    }
    @State private var servingSizeText: String = "100"
    @State private var servingUnit: String = "g"
    @State private var proteinText: String = ""
    @State private var carbsText: String = ""
    @State private var fatText: String = ""

    private var isValid: Bool {
        !name.isEmpty && Double(caloriesText) != nil && Double(servingSizeText) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Pflichtangaben") {
                    TextField("Name", text: $name)
                    HStack {
                        TextField("Kalorien", text: $caloriesText).keyboardType(.decimalPad)
                        Text("kcal").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Portionsgröße", text: $servingSizeText).keyboardType(.decimalPad)
                        TextField("Einheit (g, ml, Stück…)", text: $servingUnit)
                    }
                }
                Section("Makros (optional)") {
                    HStack {
                        TextField("Protein", text: $proteinText).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Kohlenhydrate", text: $carbsText).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Fett", text: $fatText).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                }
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
                            name: name,
                            caloriesPerServing: Double(caloriesText) ?? 0,
                            servingSize: Double(servingSizeText) ?? 100,
                            servingUnit: servingUnit,
                            proteinPerServing: Double(proteinText),
                            carbsPerServing: Double(carbsText),
                            fatPerServing: Double(fatText),
                            source: .manual
                        )
                        modelContext.insert(item)
                        dismiss()
                        onCreate(item)
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}
