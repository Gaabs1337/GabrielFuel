import SwiftUI
import SwiftData

/// Confirmation sheet when logging a Recipe. User adjusts portion factor, sees the
/// resulting kcal preview, then taps "Loggen". Creates ONE LogEntry with combined values.
struct LogRecipeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    let recipe: Recipe
    let mealType: MealType
    let date: Date
    let onLogged: () -> Void

    @State private var portion: Double = 1.0

    /// Effective kcal for the logged entry: per-serving × portion factor.
    private var loggedKcal: Double {
        recipe.caloriesPerServing * portion
    }
    private var loggedProtein: Double? { recipe.proteinPerServing.map { $0 * portion } }
    private var loggedCarbs: Double? { recipe.carbsPerServing.map { $0 * portion } }
    private var loggedFat: Double? { recipe.fatPerServing.map { $0 * portion } }

    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    /// Human-readable explanation of the recipe yield, formatted in clean German.
    private var yieldExplanation: String {
        if recipe.servingsYield <= 1.05 {
            return "Das Rezept ergibt eine Portion — wenn du alles isst, gib 1.0 ein. Bei der Hälfte: 0.5."
        }
        let yieldStr = recipe.servingsYield.truncatingRemainder(dividingBy: 1) == 0
            ? "\(Int(recipe.servingsYield))"
            : String(format: "%.1f", recipe.servingsYield)
        return "Das Rezept ergibt \(yieldStr) Portionen. Eine 1.0-Portion entspricht einem dieser Anteile — bei zwei Portionen tippe 2.0."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Rezept") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.name).font(.headline)
                        if let notes = recipe.notes {
                            Text(notes).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Wieviel davon?") {
                    Stepper(value: $portion, in: 0.1...10, step: 0.1) {
                        HStack {
                            Text("Portion")
                            Spacer()
                            Text(String(format: "%.1f", portion))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(yieldExplanation)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Section("Wird geloggt") {
                    HStack {
                        Text("Mahlzeit")
                        Spacer()
                        Text(mealType.rawValue).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Kalorien")
                        Spacer()
                        Text("\(Int(loggedKcal)) kcal").foregroundStyle(.secondary).monospacedDigit()
                    }
                    if let p = loggedProtein {
                        macroRow("Protein", value: p, color: Color(hex: "#4A90D9"))
                    }
                    if let c = loggedCarbs {
                        macroRow("Kohlenhydrate", value: c, color: Color(hex: "#F5A623"))
                    }
                    if let f = loggedFat {
                        macroRow("Fett", value: f, color: Color(hex: "#D0021B"))
                    }
                }
            }
            .navigationTitle("Rezept loggen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Loggen") { log() }
                        .disabled(loggedKcal <= 0)
                }
            }
        }
    }

    @ViewBuilder
    private func macroRow(_ label: String, value: Double, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
            Spacer()
            Text(String(format: "%.1f g", value)).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private func log() {
        let entry = LogEntry(
            foodName: recipe.name,
            servings: portion,
            calories: loggedKcal,
            protein: loggedProtein,
            carbs: loggedCarbs,
            fat: loggedFat,
            mealType: mealType,
            date: date
        )
        modelContext.insert(entry)
        recipe.lastUsedAt = Date()

        if syncEnabled {
            let kcal = loggedKcal
            let p = loggedProtein
            let c = loggedCarbs
            let f = loggedFat
            let entryDate = date
            let entryId = entry.id
            Task {
                try? await healthKitService.writeCalories(kcal, date: entryDate, externalId: entryId)
                try? await healthKitService.writeMacros(protein: p, carbs: c, fat: f, date: entryDate, externalId: entryId)
            }
        }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismiss()
        onLogged()
    }
}
