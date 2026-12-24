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
                    Text(Energy.text(suggested)).foregroundStyle(Color.textSecondary)
                }
                Section("Dein Ziel") {
                    HStack {
                        TextField(Energy.unit, value: Energy.field($entered), format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                        Text(Energy.unit).foregroundStyle(Color.textSecondary)
                    }
                    Text("Wird auf Schritte von \(Energy.text(25)) gerundet, mindestens \(Energy.text(AdaptiveAlgorithmService.minimumCalorieTarget)).")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .themedForm()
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
