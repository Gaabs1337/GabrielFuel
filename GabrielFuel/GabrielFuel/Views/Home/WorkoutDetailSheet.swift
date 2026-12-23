import SwiftUI
import HealthKit

/// Detail breakdown of today's workouts after dedup. Shows kept workouts (✓),
/// deduped duplicates (⊘), and source app names. User can launch manual entry from here.
struct WorkoutDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var workoutService: WorkoutService
    let date: Date
    let onAddManual: () -> Void

    @State private var summary: DailyWorkoutSummary
    @State private var pendingDelete: DedupedWorkout?
    @State private var deleteError: String?

    init(date: Date, summary: DailyWorkoutSummary, onAddManual: @escaping () -> Void) {
        self.date = date
        self.onAddManual = onAddManual
        _summary = State(initialValue: summary)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("Total verbrannt")
                        Spacer()
                        Text("\(Int(summary.totalKcal.rounded()).formatted()) kcal")
                            .font(.appHeadline)
                            .monospacedDigit()
                    }
                    if summary.duplicateCount > 0 {
                        Text("\(summary.duplicateCount) Duplikat\(summary.duplicateCount == 1 ? "" : "e") zusammengeführt — wahrscheinlich gleiches Workout aus zwei Quellen.")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }

                Section("Workouts heute") {
                    if summary.workouts.isEmpty {
                        Text("Keine Workouts heute. Apple Watch oder Tracking-Apps schreiben hier hinein.")
                            .foregroundStyle(Color.textSecondary)
                            .font(.appBody)
                    } else {
                        ForEach(summary.workouts) { dw in
                            workoutRow(dw)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    if dw.isDeletable {
                                        Button(role: .destructive) {
                                            pendingDelete = dw
                                        } label: {
                                            Label("Löschen", systemImage: "trash")
                                        }
                                    }
                                }
                        }
                    }
                }

                Section {
                    Button(action: onAddManual) {
                        Label("Manuell erfassen", systemImage: "plus.circle.fill")
                    }
                }
            }
            .navigationTitle("Heute trainiert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .confirmationDialog(
                "Workout löschen?",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                presenting: pendingDelete
            ) { dw in
                Button("Löschen", role: .destructive) {
                    Task { await performDelete(dw) }
                }
                Button("Abbrechen", role: .cancel) { pendingDelete = nil }
            } message: { dw in
                Text("\(dw.activityName) · \(dw.durationMinutes) min · \(Int(dw.kcal.rounded())) kcal wird aus Apple Health entfernt.")
            }
            .alert("Löschen fehlgeschlagen", isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )) {
                Button("OK", role: .cancel) { deleteError = nil }
            } message: {
                Text(deleteError ?? "")
            }
        }
    }

    private func performDelete(_ dw: DedupedWorkout) async {
        do {
            try await workoutService.deleteWorkout(dw.workout)
            let refreshed = await workoutService.dailyWorkoutSummary(for: date)
            await MainActor.run {
                summary = refreshed
                pendingDelete = nil
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        } catch {
            await MainActor.run {
                pendingDelete = nil
                deleteError = "Das Workout konnte nicht gelöscht werden. Hier lassen sich nur in GabrielFuel erfasste Workouts entfernen — Einträge aus Apple Watch oder anderen Apps musst du in der jeweiligen Quelle löschen.\n\n(\(error.localizedDescription))"
            }
        }
    }

    @ViewBuilder
    private func workoutRow(_ dw: DedupedWorkout) -> some View {
        HStack {
            statusGlyph(dw.isUsedInTotal)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(dw.activityName).font(.appHeadline)
                    Text("(\(dw.sourceName))").font(.appCaption).foregroundStyle(Color.textTertiary)
                }
                Text("\(dw.durationMinutes) min · \(Int(dw.kcal.rounded())) kcal")
                    .font(.appCaption)
                    .foregroundStyle(dw.isUsedInTotal ? Color.textSecondary : Color.textTertiary)
            }
            Spacer()
            if !dw.isUsedInTotal {
                Text("Duplikat")
                    .font(.appPill)
                    .foregroundStyle(Color.textTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.themeBorder.opacity(0.5))
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func statusGlyph(_ used: Bool) -> some View {
        if used {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
            Image(systemName: "circle.slash").foregroundStyle(Color.textTertiary)
        }
    }
}
