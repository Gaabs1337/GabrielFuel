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
                    .font(.appTitle)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heute trainiert").font(.appHeadline)
                    Text(loaded ? statusText : "Lade...")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Text("\(Int(summary.totalKcal)) kcal")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textSecondary)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                    )
            )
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
