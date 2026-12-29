import SwiftUI
import SwiftData
import Charts

struct WeightChartView: View {
    let entries: [WeightEntry]       // chart range (filtered by date picker)
    let onAddWeight: () -> Void      // opens modal for a specific date

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var allWeightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]

    /// Debounced HealthKit sync task — cancelled and rescheduled on every stepper tap.
    /// Mirrors `WeightTrackingCard.saveTask` so the Stats stepper doesn't write a fresh
    /// HK sample per tap. Audit fix I-3.
    @State private var hkSyncTask: Task<Void, Never>? = nil

    /// Presents the full weight history (edit + delete each entry).
    @State private var showHistory = false
    @State private var persistenceError: String?
    /// The weigh-in pinned by tapping the chart.
    @State private var pinnedID: UUID?
    @Environment(\.openStatsDay) private var openStatsDay

    private var sorted: [WeightEntry] { entries.sorted { $0.date < $1.date } }

    private var todayEntry: WeightEntry? {
        allWeightEntries.first { Calendar.current.isDateInToday($0.date) }
    }

    private var delta: Double? {
        guard let first = sorted.first, let last = sorted.last,
              first.id != last.id else { return nil }
        return last.weight - first.weight
    }

    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header row
            HStack(alignment: .center) {
                Text("Gewicht").font(.appHeadline).foregroundStyle(Color.textPrimary)
                Spacer()
                if let d = delta {
                    deltaPill(d)
                }
                Button { showHistory = true } label: {
                    Image(systemName: "list.bullet")
                        .foregroundStyle(Color.textSecondary)
                        .font(.appHeadline)
                }
                .accessibilityLabel("Gewichtsverlauf bearbeiten")
                .padding(.leading, 8)
                Button(action: onAddWeight) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Color.seaGlass)
                        .font(.appHeadline)
                }
                .accessibilityLabel("Gewicht eintragen")
                .padding(.leading, 8)
            }
            .padding(.bottom, 14)

            // Inline weight stepper (today's entry)
            if let entry = todayEntry {
                weightStepper(entry: entry)
                    .padding(.bottom, 16)
            } else {
                noEntryToday
                    .padding(.bottom, 16)
            }

            // Chart
            if entries.isEmpty {
                Text("Noch keine Gewichtseinträge")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                weightChart
                if let pinned {
                    pinnedDetail(pinned)
                        .padding(.top, 12)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else if sorted.count > 1 {
                    Text("Tippe auf einen Punkt für Details")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                        .padding(.top, 8)
                }
            }
        }
        .padding()
        .premiumCard()
        .sheet(isPresented: $showHistory) {
            WeightHistorySheet()
        }
        .alert("Gewicht konnte nicht gespeichert werden", isPresented: Binding(
            get: { persistenceError != nil },
            set: { if !$0 { persistenceError = nil } }
        )) {
            Button("OK", role: .cancel) { persistenceError = nil }
        } message: {
            Text(persistenceError ?? "Bitte versuche es erneut.")
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func weightStepper(entry: WeightEntry) -> some View {
        HStack(spacing: 0) {
            // Minus — neutral seaGlass-tinted control
            stepperButton(systemName: "minus", color: Color.seaGlass) {
                adjustWeight(entry: entry, delta: -0.1)
            }
            .accessibilityLabel("Gewicht senken")

            Spacer()

            // Weight display
            VStack(spacing: 3) {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(String(german: "%.1f", entry.weight))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.15), value: entry.weight)
                    Text("kg")
                        .font(.appHeadline)
                        .foregroundStyle(Color.textSecondary)
                        .padding(.bottom, 4)
                }
                Label("heute", systemImage: "clock")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
                    .labelStyle(.titleAndIcon)
            }

            Spacer()

            // Plus
            stepperButton(systemName: "plus", color: Color.seaGlass) {
                adjustWeight(entry: entry, delta: +0.1)
            }
            .accessibilityLabel("Gewicht erhöhen")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .background(Color.bgTertiary)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var noEntryToday: some View {
        HStack {
            Image(systemName: "scalemass")
                .foregroundStyle(Color.textSecondary)
                .font(.appHeadline)
            Text("Kein Eintrag für heute")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
            Spacer()
            Button(action: onAddWeight) {
                Text("Eintragen")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.seaGlassDim)
                    .clipShape(Capsule())
            }
        }
        .padding(12)
        .background(Color.bgTertiary)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var weightChart: some View {
        Chart {
            ForEach(sorted, id: \.id) { entry in
                LineMark(
                    x: .value("Datum", entry.date, unit: .day),
                    y: .value("kg", entry.weight),
                    series: .value("Serie", "Gewicht")
                )
                .foregroundStyle(Color.textPrimary)
                .interpolationMethod(.catmullRom)

                // Without an explicit base the area runs down to 0 kg, far below the
                // visible axis, and painted over the cards underneath.
                AreaMark(
                    x: .value("Datum", entry.date, unit: .day),
                    yStart: .value("Basis", yDomain.lowerBound),
                    yEnd: .value("kg", entry.weight)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.textPrimary.opacity(0.18), .clear],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)

                PointMark(
                    x: .value("Datum", entry.date, unit: .day),
                    y: .value("kg", entry.weight)
                )
                .foregroundStyle(Color.textPrimary)
                .symbolSize(30)
            }

            if let pinned {
                RuleMark(x: .value("Datum", pinned.date, unit: .day))
                    .foregroundStyle(Color.seaGlass.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(
                    x: .value("Datum", pinned.date, unit: .day),
                    y: .value("kg", pinned.weight)
                )
                .foregroundStyle(Color.seaGlass)
                .symbolSize(150)
                PointMark(
                    x: .value("Datum", pinned.date, unit: .day),
                    y: .value("kg", pinned.weight)
                )
                .foregroundStyle(Color.bgPrimary)
                .symbolSize(30)
            }

            // Trend line — brand teal so the smoothed signal pops vs. the
            // raw neutral series.
            ForEach(trendLine, id: \.date) { point in
                LineMark(
                    x: .value("Datum", point.date, unit: .day),
                    y: .value("kg", point.weight),
                    series: .value("Serie", "Trend")
                )
                .foregroundStyle(Color.seaGlass)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5]))
            }
        }
        .chartYScale(domain: yDomain)
        .chartXAxis {
            YearAwareAxis(
                from: sorted.first?.date ?? Date(),
                to: sorted.last?.date ?? Date(),
                stride: .day,
                count: axisStride
            ).marks(centered: nil)
        }
        .chartYAxisLabel("kg", position: .trailing)
        .chartOverlay { proxy in
            // A plain tap inside a ScrollView: chartXSelection would wait for a
            // drag and fight the scroll, so the nearest weigh-in is pinned on tap.
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let plot = proxy.plotFrame else { return }
                        let x = location.x - geo[plot].origin.x
                        guard let date: Date = proxy.value(atX: x),
                              let nearest = nearestEntry(to: date) else { return }
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            pinnedID = nearest.id == pinnedID ? nil : nearest.id
                        }
                    }
            }
        }
        .sensoryFeedback(.selection, trigger: pinnedID)
        .frame(height: 160)
    }

    // MARK: - Selection

    private var pinned: WeightEntry? {
        guard let pinnedID else { return nil }
        return sorted.first { $0.id == pinnedID }
    }

    private func nearestEntry(to date: Date) -> WeightEntry? {
        sorted.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    /// Context for one weigh-in: change since the previous one, the smoothed
    /// trend that day and what was eaten, so a spike can be read at a glance
    /// ("salty dinner yesterday") instead of panicking about one number.
    @ViewBuilder
    private func pinnedDetail(_ entry: WeightEntry) -> some View {
        let cal = Calendar.current
        let index = sorted.firstIndex { $0.id == entry.id }
        let previous = index.flatMap { $0 > 0 ? sorted[$0 - 1] : nil }
        let change = previous.map { entry.weight - $0.weight }
        let trend = trendLine.first { cal.isDate($0.date, inSameDayAs: entry.date) }?.weight
        let dayBefore = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: entry.date)) ?? entry.date
        let dayBeforeEnd = cal.date(byAdding: .day, value: 1, to: dayBefore) ?? dayBefore.addingTimeInterval(86_400)
        let dayBeforeEntries = (try? modelContext.fetch(FetchDescriptor<LogEntry>(
            predicate: #Predicate<LogEntry> { $0.date >= dayBefore && $0.date < dayBeforeEnd }
        ))) ?? []
        let kcalDayBefore = dayBeforeEntries.reduce(0) { $0 + $1.calories }

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DateHelper.fullDay(entry.date))
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(german: "%.1f", entry.weight))
                            .font(.system(size: 30, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.textPrimary)
                            .contentTransition(.numericText(value: entry.weight))
                        Text("kg").font(.appBody).foregroundStyle(Color.textSecondary)
                    }
                }
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { pinnedID = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Auswahl schließen")
            }

            HStack(spacing: 8) {
                if let change {
                    detailChip(
                        icon: change <= 0 ? "arrow.down.right" : "arrow.up.right",
                        text: String(german: "%@%.1f kg seit letzter Wiegung", change > 0 ? "+" : "", change),
                        tint: abs(change) < 0.05 ? Color.textSecondary : (change < 0 ? Color.seaGlass : Color.orange)
                    )
                }
                if let trend {
                    detailChip(icon: "waveform.path", text: String(german: "Trend %.1f", trend), tint: Color.seaGlass)
                }
            }

            if kcalDayBefore > 0 {
                Text("Am Vortag \(Energy.text(kcalDayBefore)) gegessen")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }

            Button {
                openStatsDay?(entry.date)
            } label: {
                HStack {
                    Text("Tag ansehen").font(.appBody.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                }
                .foregroundStyle(Color.seaGlass)
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.seaGlass.opacity(0.10)))
            }
            .buttonStyle(PremiumPressStyle())
            .accessibilityIdentifier("weight.openDay")
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.bgTertiary)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.seaGlass.opacity(0.3), lineWidth: 0.75)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weight.pinned")
    }

    private func detailChip(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold))
            Text(text).font(.appCaption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(tint.opacity(0.12)))
    }

    /// Days between axis labels. Computed from the actual date span so 90 days
    /// of weight entries don't collapse into 13 overlapping labels (the bug
    /// the user surfaced). Targets ~6 labels regardless of range.
    private var axisStride: Int {
        guard let first = sorted.first?.date, let last = sorted.last?.date else { return 1 }
        let days = Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
        return ChartResolution.axisStrideDays(forSpanDays: max(1, days))
    }

    /// Padded weight range so the chart doesn't auto-scale from 0 to 100. A
    /// person's weight rarely moves by more than a few kg in the visible
    /// window, so a tight domain around the actual values keeps the trend
    /// readable instead of compressing into a flat line.
    private var yDomain: ClosedRange<Double> {
        let values = sorted.map(\.weight)
        guard let lo = values.min(), let hi = values.max() else { return 60...100 }
        if hi - lo < 1 { return (lo - 2)...(hi + 2) }
        let padding = max(1.0, (hi - lo) * 0.15)
        return (lo - padding)...(hi + padding)
    }

    // MARK: - Helpers

    private func stepperButton(systemName: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 50, height: 50)
                .background(color.opacity(0.12))
                .clipShape(Circle())
        }
    }

    private func deltaPill(_ d: Double) -> some View {
        // Audit fix I-8: color is goal-mode-aware. Cut → loss is good (seaGlass).
        // Bulk → gain is good. Maintain → only the neutral band is seaGlass.
        let mode = settings.first?.goalMode
        let color: Color
        if abs(d) < 0.05 {
            color = (mode ?? .maintain) == .maintain ? Color.seaGlass : Color.textTertiary
        } else if GoalMode.trendIsPositive(delta: d, mode: mode) {
            color = Color.seaGlass
        } else {
            color = Color.warningRed
        }
        return Text(String(german: "%+.1f kg", d))
            .font(.appCaption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }

    /// Trend points to overlay on the weight chart. When adaptive mode is on, uses the
    /// algorithm's EWMA-smoothed trend (matches what the check-in math uses). Otherwise
    /// falls back to the simple linear regression that existed before Phase 2.
    private var trendLine: [(date: Date, weight: Double)] {
        let adaptive = settings.first?.adaptiveModeEnabled ?? false
        if adaptive {
            // EWMA trend, restricted to the chart's filtered date range.
            let allTrend = TrendWeightCalculator.computeTrend(weighings: allWeightEntries)
            guard let firstDate = sorted.first?.date,
                  let lastDate = sorted.last?.date else { return [] }
            return allTrend
                .filter { $0.date >= firstDate && $0.date <= lastDate }
                .map { (date: $0.date, weight: $0.trend) }
        } else {
            // Linear regression over actual elapsed calendar days so irregular weigh-in gaps don't skew the slope.
            guard sorted.count >= 2, let origin = sorted.first?.date else { return [] }
            let xs = sorted.map { $0.date.timeIntervalSince(origin) / 86_400.0 }
            let ys = sorted.map { $0.weight }
            let n = Double(xs.count)
            let sumX = xs.reduce(0, +), sumY = ys.reduce(0, +)
            let sumXY = zip(xs, ys).reduce(0.0) { $0 + $1.0 * $1.1 }
            let sumX2 = xs.reduce(0.0) { $0 + $1 * $1 }
            let denom = n * sumX2 - sumX * sumX
            guard denom > 1e-9 else { return [] }
            let slope = (n * sumXY - sumX * sumY) / denom
            let intercept = (sumY - slope * sumX) / n
            return zip(sorted, xs).map { e, x in
                (date: e.date, weight: slope * x + intercept)
            }
        }
    }

    // MARK: - Weight Adjustment

    private func adjustWeight(entry: WeightEntry, delta: Double) {
        let raw = entry.weight * 10 + delta * 10
        let rounded = raw.rounded()
        // Audit fix M-5: clamp to a sensible physical range so users mashing −
        // can't drive their tracked weight to 1.0 kg (or above 300).
        let newWeight = min(300.0, max(30.0, rounded / 10))
        entry.weight = newWeight
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        // Audit fix I-3: debounce the HK write so rapid +/- taps batch into a single
        // sample instead of one per tap. Matches the 0.5s window WeightTrackingCard uses.
        // Also updates settings.healthKitLastSync after a successful write to stay in
        // line with the other write paths.
        let entryId = entry.id
        let entryDate = entry.date
        // Audit fix I-1: capture rooted settings before the Task so the post-write
        // mutation can't silently no-op on first-session installs.
        let rootedSettings = syncEnabled ? modelContext.ensuredUserSettings(from: settings) : nil
        hkSyncTask?.cancel()
        hkSyncTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000) // 0.5s
            guard !Task.isCancelled else { return }
            do {
                try modelContext.save()
            } catch {
                modelContext.rollback()
                persistenceError = error.localizedDescription
                return
            }
            // Remove prior HK sample for this entry UUID first so updates don't append duplicates.
            await healthKitService.deleteWeightSamples(externalId: entryId)
            guard syncEnabled else { return }
            let ok = await healthKitService.mirrorWeight(newWeight, date: entryDate, externalId: entryId)
            if ok { rootedSettings?.healthKitLastSync = Date() }
        }
    }
}
