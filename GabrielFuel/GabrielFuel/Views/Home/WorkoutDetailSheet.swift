import SwiftUI
import HealthKit

/// Detail breakdown of today's workouts after dedup. Shows kept workouts (✓),
/// deduped duplicates (⊘), and source app names. User can launch manual entry from here.
struct WorkoutDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let summary: DailyWorkoutSummary
    let onAddManual: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("Total verbrannt")
                        Spacer()
                        Text("\(Int(summary.totalKcal).formatted()) kcal")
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
                Text("\(dw.durationMinutes) min · \(Int(dw.kcal)) kcal")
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
