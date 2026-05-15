import SwiftUI
import SwiftData

/// Quick-add water modal. Three preset buttons (200/500/custom) for friction-less entry.
struct AddWaterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let date: Date

    @State private var customMl: Int = 250

    var body: some View {
        NavigationStack {
            Form {
                Section("Schnellwahl") {
                    HStack(spacing: 12) {
                        quickButton(200, label: "Glas")
                        quickButton(330, label: "Dose")
                        quickButton(500, label: "Flasche")
                    }
                }

                Section("Eigene Menge") {
                    HStack {
                        Stepper(value: $customMl, in: 50...2000, step: 50) {
                            Text("\(customMl) ml").monospacedDigit()
                        }
                    }
                    Button(action: { add(amount: customMl) }) {
                        Text("\(customMl) ml hinzufügen")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle("Wasser hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func quickButton(_ amount: Int, label: String) -> some View {
        Button(action: { add(amount: amount) }) {
            VStack(spacing: 4) {
                Text("\(amount)").font(.appHeadline).monospacedDigit()
                Text("ml").font(.appCaption).foregroundStyle(Color.textSecondary)
                Text(label).font(.appCaption).foregroundStyle(Color.textTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.bordered)
        .tint(.blue)
    }

    private func add(amount: Int) {
        let entry = WaterEntry(amountMl: amount, date: date)
        modelContext.insert(entry)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismiss()
    }
}
