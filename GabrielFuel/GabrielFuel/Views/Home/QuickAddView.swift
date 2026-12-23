import SwiftUI
import SwiftData

struct QuickAddView: View {
    let mealType: MealType
    let date: Date
    let onPrepare: ((FoodLogDraft) -> Void)?
    let onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var caloriesText: String = ""
    @State private var name: String = "Quick-Add"
    @State private var proteinText = ""
    @State private var carbsText = ""
    @State private var fatText = ""

    /// Parses localized decimal input and treats an empty optional field as nil.
    private func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    private var parsedCalories: Double? { number(caloriesText).map(Energy.kcal(fromInput:)) }
    private var macroInputsAreValid: Bool {
        [proteinText, carbsText, fatText].allSatisfy { text in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || (number(trimmed).map { $0 >= 0 } == true)
        }
    }
    private var canSubmit: Bool { (parsedCalories ?? 0) > 0 && macroInputsAreValid }

    var body: some View {
        Form {
            Section("Name (optional)") {
                TextField("Beschreibung", text: $name)
                    .accessibilityIdentifier("quickadd.name")
            }
            Section("Kalorien") {
                TextField("0", text: $caloriesText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("quickadd.kcal")
                Text(Energy.unit).font(.appHeadline).foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity)
            }
            Section("Makros (optional)") {
                HStack {
                    Text("Protein")
                    Spacer()
                    TextField("0", text: $proteinText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("quickadd.protein")
                    Text("g").foregroundStyle(Color.textSecondary)
                }
                HStack {
                    Text("Kohlenhydrate")
                    Spacer()
                    TextField("0", text: $carbsText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("quickadd.carbs")
                    Text("g").foregroundStyle(Color.textSecondary)
                }
                HStack {
                    Text("Fett")
                    Spacer()
                    TextField("0", text: $fatText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("quickadd.fat")
                    Text("g").foregroundStyle(Color.textSecondary)
                }
                if !macroInputsAreValid {
                    Label("Bitte nur Werte ab 0 eingeben", systemImage: "exclamationmark.circle")
                        .font(.appCaption)
                        .foregroundStyle(Color.warningRed)
                }
            }
            Button("Hinzufügen") {
                guard let kcal = parsedCalories, kcal > 0, macroInputsAreValid else { return }
                // The name field is optional and pre-filled with "Quick-Add"; a user
                // who clears it would otherwise log a blank-titled row on Home.
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let draft = FoodLogDraft(
                    foodName: trimmed.isEmpty ? "Quick-Add" : trimmed,
                    servings: 1,
                    servingLabel: nil,
                    calories: kcal,
                    protein: number(proteinText),
                    carbs: number(carbsText),
                    fat: number(fatText),
                    mealType: mealType,
                    date: date
                )
                if let onPrepare {
                    onPrepare(draft)
                } else {
                    FoodLogger.logBatch(
                        [draft],
                        context: modelContext,
                        healthKit: healthKitService,
                        settings: modelContext.ensuredUserSettings(from: settings)
                    )
                }
                let gen = UIImpactFeedbackGenerator(style: .medium)
                gen.impactOccurred()
                onDone()
            }
            // Mirror the action's `kcal > 0` guard exactly, so a non-positive value
            // (e.g. a pasted "-50") disables the button instead of a dead no-op tap.
            .disabled(!canSubmit)
            // Match the app accent — inside this Form the button fell back to the
            // system tint and rendered orange, the only off-brand button in the app.
            .tint(Color.seaGlass)
            .foregroundStyle(canSubmit ? Color.seaGlass : Color.textTertiary)
        }
        .decimalKeyboardDoneButton()
    }
}
