import SwiftUI
import SwiftData
import Charts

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
    @State private var persistenceError: String?

    private var latest: WeightEntry? { weightEntries.first }

    private var displayedWeight: Double? {
        localWeight ?? latest?.weight
    }

    /// Weekly rate of change, normalised over the ACTUAL gap to the reference
    /// entry (the most recent one ≥7 days old). Displayed as "kg/Wo" — the raw
    /// diff overstated the rate whenever the user hadn't weighed for a while
    /// (e.g. a 2-kg drop over a 28-day gap showed as "2.0 kg/Wo" instead of 0.5).
    /// Nil when the user hasn't been weighing long enough for a trend.
    private var trend7dKg: Double? {
        guard let latest = latest else { return nil }
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        guard let reference = weightEntries.first(where: { $0.date <= cutoff }) else { return nil }
        let gapDays = latest.date.timeIntervalSince(reference.date) / 86_400
        guard gapDays > 0 else { return nil }
        return (latest.weight - reference.weight) / gapDays * 7
    }

    private var todaysEntry: WeightEntry? {
        let today = Calendar.current.startOfDay(for: Date())
        return weightEntries.first { Calendar.current.startOfDay(for: $0.date) == today }
    }

    private var lastWeighedText: String {
        guard let latest else { return "Noch nicht gewogen" }
        let cal = Calendar.current
        if cal.isDateInToday(latest.date) { return "Heute gewogen" }
        if cal.isDateInYesterday(latest.date) { return "Gestern gewogen" }
        let days = max(1, cal.dateComponents([.day], from: cal.startOfDay(for: latest.date), to: cal.startOfDay(for: Date())).day ?? 1)
        return days == 1 ? "Vor 1 Tag gewogen" : "Vor \(days) Tagen gewogen"
    }

    /// Earliest lifetime weigh-in — the reference point for goal progress.
    /// `weightEntries` is reverse-sorted by date, so `.last` is the oldest.
    private var startWeightKg: Double? { weightEntries.last?.weight }

    private var goalProgress: WeightCardMetrics.GoalProgress? {
        guard let target = settings.targetWeightKg,
              let start = startWeightKg,
              let current = displayedWeight else { return nil }
        return WeightCardMetrics.goalProgress(startKg: start, currentKg: current, targetKg: target)
    }

    private var sparklineData: WeightCardMetrics.SparklineData {
        WeightCardMetrics.sparkline(entries: weightEntries)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("GEWICHT")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Spacer()
                if displayedWeight != nil {
                    Text(lastWeighedText)
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }

            if let weight = displayedWeight {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            showAddWeightSheet = true
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(String(format: "%.1f", weight))
                                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Color.textPrimary)
                                    .contentTransition(.numericText())
                                    .lineLimit(1)
                                    .fixedSize()
                                Text("kg")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Aktuelles Gewicht: \(String(format: "%.1f", weight)) kg. Tippen für freie Eingabe.")

                        if let trend = trend7dKg {
                            trendPill(trend)
                        }
                    }

                    Spacer()

                    glowStepper
                }

                if sparklineData.isVisible {
                    sparkline(sparklineData)
                }

                if let gp = goalProgress, let target = settings.targetWeightKg {
                    goalBar(gp, target: target)
                }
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
        .alert("Gewicht konnte nicht gespeichert werden", isPresented: Binding(
            get: { persistenceError != nil },
            set: { if !$0 { persistenceError = nil } }
        )) {
            Button("OK", role: .cancel) { persistenceError = nil }
        } message: {
            Text(persistenceError ?? "Bitte versuche es erneut.")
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

    private var glowStepper: some View {
        HStack(spacing: 0) {
            stepperGlyph(systemImage: "minus", label: "Gewicht verringern") {
                adjust(by: -0.1)
            }
            Rectangle()
                .fill(Color.seaGlass.opacity(0.4))
                .frame(width: 0.75, height: 26)
            stepperGlyph(systemImage: "plus", label: "Gewicht erhöhen") {
                adjust(by: 0.1)
            }
        }
        .background(
            LinearGradient(
                colors: [Color.seaGlass.opacity(0.26), Color.seaGlass.opacity(0.14)],
                startPoint: .top, endPoint: .bottom
            )
        )
        .overlay(Capsule().strokeBorder(Color.seaGlass.opacity(0.45), lineWidth: 0.75))
        .clipShape(Capsule())
        .shadow(color: Color.seaGlass.opacity(0.30), radius: 9, y: 2)
    }

    private func stepperGlyph(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Color.seaGlassGlow)
                .frame(width: 52, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func sparkline(_ data: WeightCardMetrics.SparklineData) -> some View {
        let line = data.trendPoints.isEmpty ? data.rawPoints : data.trendPoints
        let allValues = line.map(\.value) + data.rawPoints.map(\.value)
        let minVal = allValues.min() ?? 70
        let maxVal = allValues.max() ?? 80
        let pad = max((maxVal - minVal) * 0.25, 0.4)
        let domainMin = minVal - pad
        let domainMax = maxVal + pad
        return ZStack(alignment: .topTrailing) {
            Chart {
                ForEach(line, id: \.date) { p in
                    AreaMark(
                        x: .value("Tag", p.date),
                        yStart: .value("Basis", domainMin),
                        yEnd: .value("kg", p.value)
                    )
                    .foregroundStyle(
                        LinearGradient(colors: [Color.seaGlass.opacity(0.28), .clear],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .interpolationMethod(.catmullRom)
                }
                ForEach(line, id: \.date) { p in
                    LineMark(x: .value("Tag", p.date), y: .value("kg", p.value))
                        .foregroundStyle(Color.seaGlass)
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                ForEach(data.rawPoints, id: \.date) { p in
                    PointMark(x: .value("Tag", p.date), y: .value("kg", p.value))
                        .foregroundStyle(Color.textPrimary.opacity(0.35))
                        .symbolSize(16)
                }
                if let last = data.rawPoints.last {
                    PointMark(x: .value("Tag", last.date), y: .value("kg", last.value))
                        .foregroundStyle(Color.seaGlass)
                        .symbolSize(42)
                }
            }
            .chartYScale(domain: domainMin...domainMax)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .frame(height: 56)

            Text("30 TAGE")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.textTertiary)
        }
    }

    private func goalBar(_ progress: WeightCardMetrics.GoalProgress, target: Double) -> some View {
        HStack(spacing: 10) {
            Text(String(format: "Ziel %.1f kg", target))
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .fixedSize()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.themeBorder)
                    Capsule().fill(Color.seaGlass)
                        .frame(width: max(0, geo.size.width * progress.fraction))
                }
            }
            .frame(height: 6)
            Text(String(format: "noch %+.1f kg", progress.remainingKg))
                .font(.appCaption)
                .foregroundStyle(Color.seaGlass)
                .fixedSize()
        }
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
        // Clamp to the same 30–300 kg physical range every other write path
        // enforces (AddWeightSheet.isValid, WeightChartView audit fix M-5) —
        // unbounded minus-taps could otherwise persist 0/negative weights that
        // poison the EWMA trend and get mirrored to HealthKit.
        let next = min(max((base + delta).roundedToPlaces(1), 30), 300)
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
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            localWeight = nil
            persistenceError = error.localizedDescription
            return
        }
        let shouldWrite = settings.healthKitSyncEnabled
        Task {
            // Replace any prior HealthKit sample for this entry UUID so debounced stepper edits never duplicate.
            await healthKitService.deleteWeightSamples(externalId: entryId)
            guard shouldWrite else { return }
            let ok = await healthKitService.mirrorWeight(value, date: entryDate, externalId: entryId)
            if ok {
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
