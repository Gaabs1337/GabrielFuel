import SwiftUI
import SwiftData

/// Inline weight tracking on Home (Stage 10B-B1).
///
/// Shows the latest weight, a 7-day trend pill, and ±0.1 kg stepper buttons.
/// Updates are optimistic locally and debounced (0.5s) before persisting — this
/// batches rapid taps into a single SwiftData write. If today already has an
/// entry, it is mutated in-place; otherwise a fresh `WeightEntry` is inserted.
/// Tapping the big weight value opens `AddWeightSheet` for free-text entry
/// (e.g. jumping to 84.2 kg without 7 taps of "+").
struct WeightTrackingCard: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query(sort: \WeightEntry.date, order: .reverse) private var weightEntries: [WeightEntry]
    @Bindable var settings: UserSettings

    /// Optimistic local override of the displayed weight while debouncing the save.
    /// Cleared back to nil once the SwiftData write happens, so the UI resumes
    /// reading from the database (which is the source of truth).
    @State private var localWeight: Double? = nil
    @State private var saveTask: Task<Void, Never>? = nil
    @State private var showAddWeightSheet = false

    private var latest: WeightEntry? { weightEntries.first }

    private var displayedWeight: Double? {
        localWeight ?? latest?.weight
    }

    /// Returns the diff between today's latest weight and the most recent entry
    /// that is ≥7 days old. Nil when the user hasn't been weighing long enough
    /// for a trend to be meaningful.
    private var trend7dKg: Double? {
        guard let latest = latest else { return nil }
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        guard let weekAgo = weightEntries.first(where: { $0.date <= cutoff }) else { return nil }
        return latest.weight - weekAgo.weight
    }

    private var todaysEntry: WeightEntry? {
        let today = Calendar.current.startOfDay(for: Date())
        return weightEntries.first { Calendar.current.startOfDay(for: $0.date) == today }
    }

    private var lastWeighedText: String {
        guard let latest else { return "Noch nicht gewogen" }
        if Calendar.current.isDateInToday(latest.date) { return "Heute gewogen" }
        if Calendar.current.isDateInYesterday(latest.date) { return "Gestern gewogen" }
        let days = Calendar.current.dateComponents([.day], from: latest.date, to: Date()).day ?? 0
        return "Vor \(days) Tagen gewogen"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("GEWICHT")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Spacer()
            }

            if let weight = displayedWeight {
                HStack(alignment: .center, spacing: 12) {
                    Button {
                        showAddWeightSheet = true
                    } label: {
                        Text(String(format: "%.1f kg", weight))
                            .font(.appNumericLg)
                            .foregroundStyle(Color.textPrimary)
                            .contentTransition(.numericText())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Aktuelles Gewicht: \(String(format: "%.1f", weight)) kg. Tippen für freie Eingabe.")

                    if let trend = trend7dKg {
                        trendPill(trend)
                    }

                    Spacer()

                    stepperButton(systemImage: "minus", label: "Gewicht verringern") {
                        adjust(by: -0.1)
                    }
                    stepperButton(systemImage: "plus", label: "Gewicht erhöhen") {
                        adjust(by: 0.1)
                    }
                }

                Text(lastWeighedText)
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            } else {
                Button {
                    showAddWeightSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "scalemass.fill")
                            .font(.appBody.weight(.semibold))
                        Text("Erstes Gewicht eintragen")
                            .font(.appBody.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.seaGlass.opacity(0.12))
                    .foregroundStyle(Color.seaGlass)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .premiumCard()
        .sheet(isPresented: $showAddWeightSheet) {
            AddWeightSheet()
        }
        .onDisappear {
            // Ensure any pending debounced save still lands when the view goes away
            // (e.g. user switches tabs mid-debounce). Cancelling would lose the edit.
            saveTask?.cancel()
            if let pending = localWeight {
                persistWeight(pending)
            }
        }
    }

    private func trendPill(_ kg: Double) -> some View {
        let arrow: String
        let color: Color
        // Audit fix I-8: pick arrow by direction (visual) but color by goal-mode-aware
        // semantics. For a bulk user, ↑ should read seaGlass (good); for a cut user,
        // ↓ reads seaGlass. Maintain: only the neutral band is seaGlass.
        if kg < -0.05 {
            arrow = "↓"
        } else if kg > 0.05 {
            arrow = "↑"
        } else {
            arrow = "→"
        }
        let mode = settings.goalMode
        if abs(kg) < 0.05 {
            // Neutral band — flat is "good" for maintain, neutral otherwise.
            color = (mode ?? .maintain) == .maintain ? Color.seaGlass : Color.textTertiary
        } else if GoalMode.trendIsPositive(delta: kg, mode: mode) {
            color = Color.seaGlass
        } else {
            color = Color.warningRed
        }
        return HStack(spacing: 4) {
            Text(arrow).font(.appPill)
            Text(String(format: "%.1f kg/Wo", abs(kg)))
                .font(.appCaption)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    private func stepperButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(Color.seaGlass)
                .frame(width: 36, height: 36)
                .background(Color.seaGlass.opacity(0.13))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Defensive fallback for `adjust(by:)` when the stepper somehow fires before
    /// any weight history exists. In normal flow this never happens — the empty-state
    /// path renders an "Erstes Gewicht eintragen" CTA that opens AddWeightSheet
    /// instead of the stepper — but if a future refactor reorders that branch,
    /// 80 kg keeps the stepper from producing a 0.1 kg entry (which would skew charts).
    /// Audit fix P-2.
    private static let defaultStartingWeightKg: Double = 80.0

    private func adjust(by delta: Double) {
        let base = displayedWeight ?? Self.defaultStartingWeightKg
        let next = (base + delta).roundedToPlaces(1)
        localWeight = next
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000) // 0.5s debounce
            guard !Task.isCancelled else { return }
            persistWeight(next)
        }
    }

    @MainActor
    private func persistWeight(_ value: Double) {
        // Audit fix M-3: capture the entry's actual date once so the HK sample timestamp
        // matches the WeightEntry's `date` field (previously HK got a fresh Date() drifted
        // by up to ~500ms from the debounced entry timestamp).
        let entryId: UUID
        let entryDate: Date
        if let today = todaysEntry {
            today.weight = value
            entryId = today.id
            entryDate = today.date
        } else {
            let new = WeightEntry(weight: value, date: Date())
            modelContext.insert(new)
            entryId = new.id
            entryDate = new.date
        }
        if settings.healthKitSyncEnabled {
            Task {
                try? await healthKitService.writeWeight(value, date: entryDate, externalId: entryId)
                await MainActor.run { settings.healthKitLastSync = Date() }
            }
        }
        localWeight = nil
    }
}

private extension Double {
    func roundedToPlaces(_ places: Int) -> Double {
        let m = pow(10.0, Double(places))
        return (self * m).rounded() / m
    }
}
