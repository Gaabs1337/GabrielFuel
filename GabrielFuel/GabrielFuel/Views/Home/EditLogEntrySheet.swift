import SwiftUI
import SwiftData

/// Sheet for editing an existing LogEntry. User can adjust servings (which proportionally
/// rescales calories/macros if the entry has a foodItem reference) or calories directly
/// (for Quick-Add entries without a foodItem). Save updates the entry in place; cancel
/// reverts to the original.
struct EditLogEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    let entry: LogEntry

    // Editable state, initialized from entry on appear
    @State private var foodName: String = ""
    @State private var servings: Double = 1.0
    @State private var calories: Double = 0
    @State private var protein: Double? = nil
    @State private var carbs: Double? = nil
    @State private var fat: Double? = nil
    @State private var initialized = false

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
                            Text("aus Datenbank").font(.caption).foregroundStyle(.tertiary)
                        }
                    } else {
                        TextField("Name", text: $foodName)
                    }
                }

                if hasFoodItem, let foodItem = entry.foodItem {
                    Section("Portionen") {
                        Stepper(value: $servings, in: 0.1...20, step: 0.1) {
                            Text(String(format: "%.1f Portionen", servings))
                                .monospacedDigit()
                        }
                        .onChange(of: servings) { _, newServings in
                            // Recompute everything from the source FoodItem
                            calories = foodItem.caloriesPerServing * newServings
                            protein = foodItem.proteinPerServing.map { $0 * newServings }
                            carbs = foodItem.carbsPerServing.map { $0 * newServings }
                            fat = foodItem.fatPerServing.map { $0 * newServings }
                        }
                        HStack {
                            Text("Kalorien")
                            Spacer()
                            Text("\(Int(calories)) kcal").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                } else {
                    // Quick-Add: edit calories directly
                    Section("Kalorien") {
                        HStack {
                            TextField("kcal", value: $calories, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                            Text("kcal").foregroundStyle(.secondary)
                        }
                    }
                }

                if protein != nil || carbs != nil || fat != nil {
                    Section("Makros") {
                        macroRow("Protein", value: protein, color: Color(hex: "#4A90D9"))
                        macroRow("Kohlenhydrate", value: carbs, color: Color(hex: "#F5A623"))
                        macroRow("Fett", value: fat, color: Color(hex: "#D0021B"))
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
            .onAppear {
                guard !initialized else { return }
                foodName = entry.foodName
                servings = entry.servings
                calories = entry.calories
                protein = entry.protein
                carbs = entry.carbs
                fat = entry.fat
                initialized = true
            }
        }
    }

    @ViewBuilder
    private func macroRow(_ label: String, value: Double?, color: Color) -> some View {
        if let v = value {
            HStack {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label)
                Spacer()
                Text(String(format: "%.1f g", v)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private func save() {
        // Compute deltas BEFORE mutating, so HealthKit sync is correct
        let oldCalories = entry.calories
        let oldProtein = entry.protein
        let oldCarbs = entry.carbs
        let oldFat = entry.fat
        let entryDate = entry.date

        entry.foodName = foodName
        entry.servings = servings
        entry.calories = calories
        entry.protein = protein
        entry.carbs = carbs
        entry.fat = fat

        // Mirror to HealthKit if enabled. We write the DELTA (newValue − oldValue) so that
        // the day's HealthKit total stays accurate. Negative deltas are valid for HealthKit.
        if syncEnabled {
            let calDelta = calories - oldCalories
            let pDelta = (protein ?? 0) - (oldProtein ?? 0)
            let cDelta = (carbs ?? 0) - (oldCarbs ?? 0)
            let fDelta = (fat ?? 0) - (oldFat ?? 0)
            let entryId = entry.id
            Task {
                if abs(calDelta) > 0.5 {
                    try? await healthKitService.writeCalories(calDelta, date: entryDate, externalId: entryId)
                }
                if abs(pDelta) > 0.1 || abs(cDelta) > 0.1 || abs(fDelta) > 0.1 {
                    try? await healthKitService.writeMacros(
                        protein: pDelta != 0 ? pDelta : nil,
                        carbs: cDelta != 0 ? cDelta : nil,
                        fat: fDelta != 0 ? fDelta : nil,
                        date: entryDate,
                        externalId: entryId
                    )
                }
            }
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
