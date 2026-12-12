import SwiftUI

/// Home screen card showing today's deduped workout calories. Tap opens detail.
struct WorkoutSummaryCard: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var workoutService: WorkoutService
    let date: Date
    let healthSyncEnabled: Bool
    var useKJ: Bool = false
    @State private var summary: DailyWorkoutSummary = .init(totalKcal: 0, workouts: [])
    @State private var showDetail = false
    @State private var showLogManual = false
    @State private var loaded = false

    private var titleText: String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Heute trainiert" }
        if cal.isDateInYesterday(date) { return "Gestern trainiert" }
        return "Training am \(DateHelper.shortFormatted(date))"
    }

    var body: some View {
        Button(action: { showDetail = true }) {
            HStack(spacing: 12) {
                Image(systemName: "figure.run.circle.fill")
                    .font(.appTitle)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleText).font(.appHeadline)
                    Text(loaded ? statusText : "Lade...")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Text(NutritionCalculator.formatGroupedCalories(summary.totalKcal, useKJ: useKJ))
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refresh() }
            }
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
            let dupWord = summary.duplicateCount == 1 ? "Duplikat" : "Duplikate"
            return "\(summary.keptCount) Workout\(summary.keptCount == 1 ? "" : "s") · \(summary.duplicateCount) \(dupWord) zusammengeführt"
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
