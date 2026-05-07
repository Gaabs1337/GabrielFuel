import SwiftUI

/// Home screen card showing today's deduped workout calories. Tap opens detail.
struct WorkoutSummaryCard: View {
    @EnvironmentObject private var workoutService: WorkoutService
    let date: Date
    @State private var summary: DailyWorkoutSummary = .init(totalKcal: 0, workouts: [])
    @State private var showDetail = false
    @State private var showLogManual = false
    @State private var loaded = false

    var body: some View {
        Button(action: { showDetail = true }) {
            HStack(spacing: 12) {
                Image(systemName: "figure.run.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heute trainiert").font(.subheadline.weight(.semibold))
                    Text(loaded ? statusText : "Lade...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int(summary.totalKcal)) kcal")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .task(id: date) { await refresh() }
        .sheet(isPresented: $showDetail) {
            WorkoutDetailSheet(summary: summary, onAddManual: {
                showDetail = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    showLogManual = true
                }
            })
        }
        .sheet(isPresented: $showLogManual, onDismiss: {
            Task { await refresh() }
        }) {
            LogWorkoutSheet(date: date)
        }
    }

    private var statusText: String {
        if summary.workouts.isEmpty { return "Noch keine Workouts erfasst" }
        if summary.duplicateCount > 0 {
            return "\(summary.keptCount) Workout\(summary.keptCount == 1 ? "" : "s") · \(summary.duplicateCount) Duplikat zusammengeführt"
        }
        return "\(summary.keptCount) Workout\(summary.keptCount == 1 ? "" : "s")"
    }

    private func refresh() async {
        let result = await workoutService.dailyWorkoutSummary(for: date)
        await MainActor.run {
            summary = result
            loaded = true
        }
    }
}
