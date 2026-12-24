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
    var initialPortion: Double = 1
    var onPrepare: ((FoodLogDraft) -> Void)? = nil
    let onLogged: () -> Void

    @State private var portion: Double = 1.0
    @State private var saveError = false

    /// Effective kcal for the logged entry: per-serving × portion factor.
    private var loggedKcal: Double {
        recipe.caloriesPerServing * portion
    }
    private var loggedProtein: Double? { recipe.proteinPerServing.map { $0 * portion } }
    private var loggedCarbs: Double? { recipe.carbsPerServing.map { $0 * portion } }
    private var loggedFat: Double? { recipe.fatPerServing.map { $0 * portion } }
    private var loggedSugar: Double? { recipe.sugarPerServing.map { $0 * portion } }
    private var loggedFiber: Double? { recipe.fiberPerServing.map { $0 * portion } }
    private var loggedSalt: Double? { recipe.saltPerServing.map { $0 * portion } }
    private var useKJ: Bool { settings.first?.useKilojoules ?? false }

    /// Human-readable explanation of the recipe yield, formatted in clean German.
    private var yieldExplanation: String {
        if recipe.servingsYield <= 1.05 {
            return "Die Mahlzeit ergibt eine Portion — wenn du alles isst, gib 1,0 ein. Bei der Hälfte: 0,5."
        }
        let yieldStr = recipe.servingsYield.truncatingRemainder(dividingBy: 1) == 0
            ? "\(Int(recipe.servingsYield))"
            : String(german: "%.1f", recipe.servingsYield)
        return "Die Mahlzeit ergibt \(yieldStr) Portionen. Eine 1,0-Portion entspricht einem dieser Anteile — bei zwei Portionen tippe 2,0."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Mahlzeit") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.name)
                            .font(.appHeadline)
                            .foregroundStyle(Color.textPrimary)
                        if let notes = recipe.notes {
                            Text(notes)
                                .font(.appCaption)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                }

                Section("Wieviel davon?") {
                    Stepper(value: $portion, in: 0.1...10, step: 0.1) {
                        HStack {
                            Text("Portion")
                                .font(.appBody)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                            Text(String(german: "%.1f", portion))
                                .font(.appNumericSm)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    Text(yieldExplanation)
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }

                Section("Wird geloggt") {
                    HStack {
                        Text("Mahlzeit")
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        Spacer()
                        Text(mealType.rawValue)
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        Text("Energie")
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        Spacer()
                        Text(NutritionCalculator.formatGroupedCalories(loggedKcal, useKJ: useKJ))
                            .font(.appNumericSm)
                            .foregroundStyle(Color.textSecondary)
                            .monospacedDigit()
                    }
                    if let p = loggedProtein {
                        macroRow(.protein, value: p)
                    }
                    if let c = loggedCarbs {
                        macroRow(.carbs, value: c)
                    }
                    if let f = loggedFat {
                        macroRow(.fat, value: f)
                    }
                    if let s = loggedSugar {
                        microRow("Zucker", value: s)
                    }
                    if let fi = loggedFiber {
                        microRow("Ballaststoffe", value: fi)
                    }
                    if let sa = loggedSalt {
                        microRow("Salz", value: sa)
                    }
                }
            }
            .themedForm()
            .navigationTitle("Mahlzeit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Loggen") { log() }
                        .disabled(loggedKcal <= 0)
                        .foregroundStyle(Color.seaGlass)
                }
            }
        }
        .onAppear { portion = initialPortion }
        .alert("Mahlzeit konnte nicht gespeichert werden", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Bitte versuche es erneut.")
        }
    }

    @ViewBuilder
    private func macroRow(_ macro: Macro, value: Double) -> some View {
        HStack {
            Text(macro.label)
                .font(.appBody)
                .foregroundStyle(macro.pair.fg)
            Spacer()
            Text("\(Int(value.rounded()))g")
                .font(.appNumericSm)
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
        }
    }

    @ViewBuilder
    private func microRow(_ label: String, value: Double) -> some View {
        HStack {
            Text(label)
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
            Spacer()
            Text(String(german: "%.1f g", value))
                .font(.appNumericSm)
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
        }
    }

    private func log() {
        let draft = FoodLogDraft(
            recipe: recipe,
            foodName: recipe.name,
            servings: portion,
            servingLabel: "Portion",
            calories: loggedKcal,
            protein: loggedProtein,
            carbs: loggedCarbs,
            fat: loggedFat,
            sugar: loggedSugar,
            fiber: loggedFiber,
            salt: loggedSalt,
            mealType: mealType,
            date: date
        )
        if let onPrepare {
            onPrepare(draft)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            dismiss()
            onLogged()
            return
        }
        guard FoodLogger.logBatch(
            [draft],
            context: modelContext,
            healthKit: healthKitService,
            settings: modelContext.ensuredUserSettings(from: settings)
        ).count == 1 else {
            saveError = true
            return
        }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismiss()
        onLogged()
    }
}
