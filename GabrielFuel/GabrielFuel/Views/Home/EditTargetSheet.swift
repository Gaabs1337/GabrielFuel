import SwiftUI

/// Modal allowing the user to override the suggested target. Quantizes the entered
/// value to 25-kcal steps before persisting (spec §7.3).
struct EditTargetSheet: View {
    @Environment(\.dismiss) private var dismiss
    let suggested: Double
    let onSave: (Double) -> Void

    @State private var entered: Double

    init(suggested: Double, onSave: @escaping (Double) -> Void) {
        self.suggested = suggested
        self.onSave = onSave
        self._entered = State(initialValue: suggested)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Vorgeschlagen") {
                    Text("\(Int(suggested).formatted()) kcal").foregroundStyle(Color.textSecondary)
                }
                Section("Dein Ziel") {
                    HStack {
                        TextField("kcal", value: $entered, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                        Text("kcal").foregroundStyle(Color.textSecondary)
                    }
                    Text("Wird auf 25 kcal-Schritte gerundet, mindestens 1.200 kcal.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .navigationTitle("Ziel anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .decimalKeyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        onSave(AdaptiveAlgorithmService.flooredCalorieTarget(entered))
                        dismiss()
                    }
                }
            }
        }
    }
}
