import SwiftUI
import SwiftData

/// Quick-add water modal. Three preset buttons (200/330/500) plus a custom stepper
/// for friction-less entry. Logged entries appear in a "Heute" list with
/// swipe-to-delete so an accidental tap can be undone — the sheet stays open after
/// each add so the running total updates live and entries can be reviewed/removed.
struct AddWaterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \WaterEntry.createdAt, order: .reverse) private var allWater: [WaterEntry]
    let date: Date

    @State private var customMl: Int = 250

    private var todaysEntries: [WaterEntry] {
        WaterEntryStore.entries(on: date, in: allWater)
    }

    private var todayTotal: Int {
        WaterEntryStore.total(on: date, in: allWater)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Heute gesamt").font(.appHeadline)
                        Spacer()
                        Text("\(todayTotal) ml")
                            .font(.appHeadline)
                            .monospacedDigit()
                            .foregroundStyle(.blue)
                            .contentTransition(.numericText())
                    }
                }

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

                if todaysEntries.isEmpty {
                    Section("Heute") {
                        Text("Noch kein Wasser erfasst.")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                    }
                } else {
                    Section {
                        ForEach(todaysEntries) { entry in
                            entryRow(entry)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) { delete(entry) } label: {
                                        Label("Löschen", systemImage: "trash")
                                    }
                                }
                        }
                    } header: {
                        Text("Heute")
                    } footer: {
                        Text("Nach links wischen zum Löschen.")
                            .font(.appCaption)
                    }
                }
            }
            .navigationTitle("Wasser")
            .navigationBarTitleDisplayMode(.inline)
            .animation(.default, value: todayTotal)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func quickButton(_ amount: Int, label: String) -> some View {
        Button(action: { add(amount: amount) }) {
            VStack(spacing: 4) {
                Text("\(amount)").font(.appTitle).monospacedDigit()
                Text("ml").font(.appCaption).foregroundStyle(Color.textSecondary)
                Text(label).font(.appCaption).foregroundStyle(Color.textTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.bordered)
        .tint(.blue)
    }

    private func entryRow(_ entry: WaterEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "drop.fill")
                .font(.appBody)
                .foregroundStyle(.blue)
            Text("\(entry.amountMl) ml")
                .font(.appHeadline)
                .monospacedDigit()
            Spacer()
            Text(entry.createdAt.formatted(date: .omitted, time: .shortened))
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
        }
    }

    private func add(amount: Int) {
        let entry = WaterEntry(amountMl: amount, date: date)
        modelContext.insert(entry)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        // Intentionally no dismiss — keep the sheet open so the running total
        // updates live and the user can add multiple servings or undo a mistake.
    }

    private func delete(_ entry: WaterEntry) {
        modelContext.delete(entry)
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }
}
