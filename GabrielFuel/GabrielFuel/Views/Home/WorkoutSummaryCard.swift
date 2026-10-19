import SwiftUI

/// Home screen card showing today's deduped workout calories. Tap opens detail.
struct WorkoutSummaryCard: View {
    @EnvironmentObject private var workoutService: WorkoutService
    let date: Date
    let healthSyncEnabled: Bool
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
                Text("\(Int(summary.totalKcal).formatted()) kcal")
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
        .onChange(of: healthSyncEnabled) { _, _ in
            Task { await refresh() }
        }
        // Audit fix M-8: chain sheets via `.sheet(onDismiss:)` instead of a 0.4s sleep.
        // The old approach worked but was fragile to iOS dismiss-timing changes.
        .sheet(isPresented: $showDetail, onDismiss: {
            if pendingLogManual {
                pendingLogManual = false
                showLogManual = true
            } else {
                // Pick up any deletions made inside the detail sheet.
                Task { await refresh() }
            }
        }) {
            WorkoutDetailSheet(date: date, summary: summary, onAddManual: {
                pendingLogManual = true
                showDetail = false
            })
        }
        .sheet(isPresented: $showLogManual, onDismiss: {
            Task { await refresh() }
        }) {
            LogWorkoutSheet(date: date)
        }
    }

    /// Set when the detail sheet's "log manual" CTA is tapped; the detail sheet's
    /// `onDismiss` reads it to chain in the log-manual sheet after the dismiss
    /// animation completes. Replaces the old DispatchQueue.asyncAfter timing.
    @State private var pendingLogManual = false

    private var statusText: String {
        if !healthSyncEnabled { return "Apple Health nicht verbunden" }
        if summary.workouts.isEmpty { return "Noch keine Workouts erfasst" }
        if summary.duplicateCount > 0 {
            return "\(summary.keptCount) Workout\(summary.keptCount == 1 ? "" : "s") · \(summary.duplicateCount) Duplikat zusammengeführt"
        }
        return "\(summary.keptCount) Workout\(summary.keptCount == 1 ? "" : "s")"
    }

    private func refresh() async {
        guard healthSyncEnabled else {
            await MainActor.run {
                summary = .init(totalKcal: 0, workouts: [])
                loaded = true
            }
            return
        }
        let result = await workoutService.dailyWorkoutSummary(for: date)
        await MainActor.run {
            summary = result
            loaded = true
        }
    }
}
