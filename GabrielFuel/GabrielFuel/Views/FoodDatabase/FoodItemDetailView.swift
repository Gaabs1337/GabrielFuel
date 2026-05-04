import SwiftUI
import SwiftData

struct FoodItemDetailView: View {
    @Bindable var item: FoodItem
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $item.name)
                }
                Section("Portion") {
                    HStack {
                        TextField("Größe", value: $item.servingSize, format: .number)
                            .keyboardType(.decimalPad)
                        TextField("Einheit", text: $item.servingUnit)
                    }
                }
                Section("Kalorien") {
                    HStack {
                        TextField("Kalorien", value: $item.caloriesPerServing, format: .number)
                            .keyboardType(.decimalPad)
                        Text("kcal").foregroundStyle(.secondary)
                    }
                }
                Section("Makros (optional)") {
                    OptionalDoubleField(label: "Protein (g)", value: $item.proteinPerServing)
                    OptionalDoubleField(label: "Kohlenhydrate (g)", value: $item.carbsPerServing)
                    OptionalDoubleField(label: "Fett (g)", value: $item.fatPerServing)
                }
                Section {
                    Toggle("Favorit", isOn: $item.isFavorite)
                }
                Section {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("Lebensmittel löschen")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        item.updatedAt = Date()
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Löschen?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    modelContext.delete(item)
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Dieses Lebensmittel wird aus deiner Datenbank entfernt.")
            }
        }
    }
}

struct OptionalDoubleField: View {
    let label: String
    @Binding var value: Double?
    @State private var text: String = ""

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                .onChange(of: text) {
                    value = Double(text)
                }
        }
        .onAppear {
            text = value.map { String(format: "%.1f", $0) } ?? ""
        }
    }
}
