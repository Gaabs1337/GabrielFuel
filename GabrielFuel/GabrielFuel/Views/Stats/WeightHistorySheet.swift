import SwiftUI
import SwiftData

/// Full weight history with edit + delete — the CRUD surface the weight feature
/// previously lacked (you could add but never correct or remove an entry).
/// Mirrors `WorkoutDetailSheet`'s List/swipe pattern: tap a row to edit it,
/// swipe to delete (with confirmation, since weight history feeds the trend).
/// Deletions also remove the matching HealthKit bodyMass sample when sync is on.
struct WeightHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query(sort: \WeightEntry.date, order: .reverse) private var entries: [WeightEntry]
    @Query private var settings: [UserSettings]

    @State private var editingEntry: WeightEntry?
    @State private var pendingDelete: WeightEntry?

    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    /// Drives the confirmation dialog off `pendingDelete` without a second flag.
    private var deleteConfirmBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    emptyState
                } else {
                    historyList
                }
            }
            .themedForm()
            .navigationTitle("Gewichtsverlauf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .sheet(item: $editingEntry) { entry in
                AddWeightSheet(editing: entry)
            }
            .confirmationDialog(
                "Eintrag löschen?",
                isPresented: deleteConfirmBinding,
                presenting: pendingDelete
            ) { entry in
                Button("Löschen", role: .destructive) { performDelete(entry) }
                Button("Abbrechen", role: .cancel) { pendingDelete = nil }
            } message: { entry in
                Text("\(String(german: "%.1f", entry.weight)) kg vom \(entry.date.formatted(.dateTime.day().month(.wide).year())) wird entfernt.")
            }
        }
    }

    // MARK: - Subviews

    private var historyList: some View {
        List {
            Section {
                ForEach(entries) { entry in
                    Button { editingEntry = entry } label: { row(entry) }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { pendingDelete = entry } label: {
                                Label("Löschen", systemImage: "trash")
                            }
                        }
                }
            } footer: {
                Text("Tippen zum Bearbeiten · nach links wischen zum Löschen")
                    .font(.appCaption)
            }
        }
    }

    private func row(_ entry: WeightEntry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "scalemass.fill")
                .foregroundStyle(Color.seaGlass)
                .font(.appHeadline)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(german: "%.1f kg", entry.weight))
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                    .monospacedDigit()
                Text(dateLabel(entry.date))
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                if let note = entry.note, !note.isEmpty {
                    Text(note)
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "scalemass")
                .font(.system(size: 44))
                .foregroundStyle(Color.textTertiary)
            Text("Noch keine Gewichtseinträge")
                .font(.appHeadline)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func dateLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Heute" }
        if Calendar.current.isDateInYesterday(date) { return "Gestern" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month().year())
    }

    private func performDelete(_ entry: WeightEntry) {
        let entryId = entry.id
        let wasSynced = syncEnabled
        // Health may still hold this weigh-in (from a scale or another app); keep the
        // foreground import from re-creating the row the user just removed.
        DismissedHealthWeights().dismiss(weight: entry.weight, on: entry.date)
        modelContext.delete(entry)
        try? modelContext.save()
        pendingDelete = nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if wasSynced {
            Task { await healthKitService.deleteWeightSamples(externalId: entryId) }
        }
    }
}
