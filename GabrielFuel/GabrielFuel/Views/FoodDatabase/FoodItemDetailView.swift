import SwiftUI
import SwiftData

struct FoodItemDetailView: View {
    @Bindable var item: FoodItem
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false

    /// Whether all three macros are present so we can render the MacroPill summary chips.
    private var hasMacros: Bool {
        item.proteinPerServing != nil || item.carbsPerServing != nil || item.fatPerServing != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $item.name)
                        .font(.appBody)
                        .foregroundStyle(Color.textPrimary)
                }
                Section("Portion") {
                    HStack {
                        TextField("Größe", value: $item.servingSize, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        TextField("Einheit", text: $item.servingUnit)
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                    }
                }
                Section("Kalorien") {
                    HStack {
                        TextField("Kalorien", value: $item.caloriesPerServing, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        Text("kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                Section("Makros (optional)") {
                    OptionalDoubleField(label: "Protein (g)", value: $item.proteinPerServing)
                    OptionalDoubleField(label: "Kohlenhydrate (g)", value: $item.carbsPerServing)
                    OptionalDoubleField(label: "Fett (g)", value: $item.fatPerServing)

                    if hasMacros {
                        HStack(spacing: 8) {
                            MacroPill(macro: .protein, value: "\(Int(item.proteinPerServing ?? 0))g")
                            MacroPill(macro: .carbs,   value: "\(Int(item.carbsPerServing ?? 0))g")
                            MacroPill(macro: .fat,     value: "\(Int(item.fatPerServing ?? 0))g")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .listRowBackground(Color.clear)
                    }
                }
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
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        item.updatedAt = Date()
                        dismiss()
                    }
                    .foregroundStyle(Color.seaGlass)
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
