import SwiftUI
import Charts

/// Wave-3 polish: three category-specific cards that replace or extend the
/// earlier static surfaces. Grouped into one file the same way PeriodInsights
/// groups its four cards.

// MARK: - Macro Distribution (time-bucketed)

/// Stacked bars showing the macro-energy split per time bucket — daily for
/// 7T, weekly for 30T, monthly for 90T/1J (see `ChartResolution.coarse`).
/// Replaces the old static arcs on the Makros category surface, which were
/// flagged in user testing as "visually weak" because they collapsed all 90
/// days into one ring.
struct MacroDistributionCard: View {
    let entries: [LogEntry]
    let range: TimeRange
    let startDate: Date
    let endDate: Date

    private var resolution: ChartResolution { ChartResolution.coarse(for: range) }

    private struct Bucket: Identifiable {
        let id: Date
        let date: Date
        let proteinKcal: Double
        let carbsKcal: Double
        let fatKcal: Double
        var totalKcal: Double { proteinKcal + carbsKcal + fatKcal }
        var proteinPct: Double { totalKcal > 0 ? proteinKcal / totalKcal * 100 : 0 }
        var carbsPct: Double   { totalKcal > 0 ? carbsKcal / totalKcal * 100 : 0 }
        var fatPct: Double     { totalKcal > 0 ? fatKcal / totalKcal * 100 : 0 }
    }

    private var buckets: [Bucket] {
        var cal = Calendar(identifier: .iso8601)
        cal.firstWeekday = 2

        // Group entries into bucket starts. iOS's `dateInterval(of:for:)` gives
        // us the start of the containing week / month / day, which is the
        // perfect grouping key.
        let grouped = Dictionary(grouping: entries) { e -> Date in
            cal.dateInterval(of: resolution.calendarComponent, for: e.date)?.start
                ?? cal.startOfDay(for: e.date)
        }

        return grouped
            .map { (start, group) -> Bucket in
                let p = group.reduce(0) { $0 + ($1.protein ?? 0) }
                let c = group.reduce(0) { $0 + ($1.carbs ?? 0) }
                let f = group.reduce(0) { $0 + ($1.fat ?? 0) }
                // Convert grams → kcal via Atwater (4/4/9). Using kcal-shares
                // rather than gram-shares makes the segments comparable: 50g
                // fat is far more energy than 50g protein, so a gram-based
                // bar would understate fat's contribution.
                return Bucket(
                    id: start,
                    date: start,
                    proteinKcal: p * 4,
                    carbsKcal:   c * 4,
                    fatKcal:     f * 9
                )
            }
            .sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Makro-Verteilung")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text(resolutionLabel)
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }

            legend

            if buckets.isEmpty {
                Text("Noch keine Makros geloggt.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                chart
            }
        }
        .padding()
        .premiumCard()
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendChip(Macro.protein.label, color: Macro.protein.pair.bg)
            legendChip(Macro.carbs.label,   color: Macro.carbs.pair.bg)
            legendChip(Macro.fat.label,     color: Macro.fat.pair.bg)
        }
    }

    private func legendChip(_ label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.appCaption).foregroundStyle(Color.textSecondary)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(buckets) { b in
                BarMark(
                    x: .value("Zeit", b.date, unit: resolution.calendarComponent),
                    y: .value("%", b.proteinPct)
                )
                .foregroundStyle(Macro.protein.pair.bg)

                BarMark(
                    x: .value("Zeit", b.date, unit: resolution.calendarComponent),
                    y: .value("%", b.carbsPct)
                )
                .foregroundStyle(Macro.carbs.pair.bg)

                BarMark(
                    x: .value("Zeit", b.date, unit: resolution.calendarComponent),
                    y: .value("%", b.fatPct)
                )
                .foregroundStyle(Macro.fat.pair.bg)
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pct = value.as(Int.self) {
                        Text("\(pct)%").font(.appPill)
                    }
                }
            }
        }
        .chartXAxis {
            YearAwareAxis(
                from: buckets.first?.date ?? Date(),
                to: buckets.last?.date ?? Date(),
                stride: resolution.calendarComponent,
                count: 1
            ).marks(format: resolution.dateFormat)
        }
        .frame(height: 180)
    }

    private var resolutionLabel: String {
        switch resolution {
        case .daily:   return "tägliche Buckets"
        case .weekly:  return "wöchentliche Buckets"
        case .monthly: return "monatliche Buckets"
        }
    }
}

private extension ChartResolution {
    /// Format string for the X-axis label at this bucket granularity.
    var dateFormat: Date.FormatStyle {
        switch self {
        case .daily:   return .dateTime.day().month(.abbreviated)
        case .weekly:  return .dateTime.day().month(.abbreviated)
        case .monthly: return .dateTime.month(.abbreviated)
        }
    }
}

// MARK: - Eating Time Pattern

/// 24-bar histogram of *when* the user logs meals (hour-of-day from each
/// entry's createdAt). Surfaces eating rhythm — bimodal lunch/dinner, late-
/// night snacking, etc. Lives under the Lebensmittel category since it's a
/// behaviour-around-food insight.
struct EatingTimePatternCard: View {
    let entries: [LogEntry]

    private struct HourBin: Identifiable {
        let id: Int
        let hour: Int
        let count: Int
    }

    private var bins: [HourBin] {
        var counts = Array(repeating: 0, count: 24)
        for e in entries {
            let h = Calendar.current.component(.hour, from: e.createdAt)
            if h >= 0 && h < 24 { counts[h] += 1 }
        }
        return counts.enumerated().map { HourBin(id: $0.offset, hour: $0.offset, count: $0.element) }
    }

    private var peakHour: Int? {
        let max = bins.max { $0.count < $1.count }
        guard let max, max.count > 0 else { return nil }
        return max.hour
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Essenszeit-Muster")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                if let peak = peakHour {
                    Text("Peak \(String(format: "%02d:00", peak))")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }

            if bins.allSatisfy({ $0.count == 0 }) {
                Text("Noch keine Logs im Zeitraum.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                Chart {
                    ForEach(bins) { bin in
                        BarMark(
                            x: .value("Stunde", bin.hour),
                            y: .value("Logs", bin.count)
                        )
                        .foregroundStyle(
                            Color.seaGlass.opacity(bin.hour == peakHour ? 1.0 : 0.55)
                        )
                    }
                }
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                        AxisValueLabel {
                            if let h = value.as(Int.self) {
                                Text(String(format: "%02d", h))
                                    .font(.appPill)
                            }
                        }
                    }
                }
                .frame(height: 130)
            }
        }
        .padding()
        .premiumCard()
    }
}

// MARK: - Goal Progress

/// Shows distance covered toward the user's target weight as a percent + a
/// thin progress bar. Calibrated to the oldest weight entry on file rather
/// than initialTDEE (which the algorithm overwrites) so the bar represents
/// "since I started tracking" rather than "since adaptive mode activated".
struct GoalProgressCard: View {
    let settings: UserSettings
    let allWeights: [WeightEntry]

    private var sorted: [WeightEntry] { allWeights.sorted { $0.date < $1.date } }
    private var startWeight: Double? { sorted.first?.weight }
    private var currentWeight: Double? { sorted.last?.weight }

    /// Returns nil when we lack the data to plot progress (no target set,
    /// fewer than 2 weight entries, etc.). The card then falls back to an
    /// empty-state message rather than rendering a 0% bar.
    private var progress: (current: Double, target: Double, start: Double, pct: Double, reached: Bool)? {
        guard let start = startWeight,
              let current = currentWeight,
              let target = settings.targetWeightKg else { return nil }
        let intendedRate = settings.weeklyRateKg ?? (target < start ? -1 : target > start ? 1 : 0)
        let reached = AdaptiveAlgorithmService.hasReachedTarget(
            current: current,
            target: target,
            goalRateKgPerWeek: intendedRate
        )
        let totalDistance = abs(start - target)
        guard totalDistance > 0 else {
            return (current, target, start, 100, true)
        }
        let signedCovered = target < start ? start - current : current - start
        let raw = signedCovered / totalDistance * 100
        return (current, target, start, reached ? 100 : min(100, raw), reached)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ziel-Fortschritt")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                if let mode = settings.goalMode {
                    Text(mode.displayName)
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }

            if let p = progress {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(german: "%.1f", p.current))
                        .font(.appNumericLg)
                        .foregroundStyle(Color.textPrimary)
                    Text("kg")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Text(String(german: "Ziel %.1f kg", p.target))
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.seaGlass.opacity(0.13))
                        Capsule()
                            .fill(p.pct >= 0 ? Color.seaGlass : Color.warningRed)
                            .frame(width: max(2, geo.size.width * (max(0, min(p.pct, 100)) / 100)))
                    }
                }
                .frame(height: 8)

                HStack {
                    Label(
                        p.reached ? "Ziel erreicht" : String(german: "%.0f%% geschafft", p.pct),
                        systemImage: p.reached ? "checkmark.circle.fill" : "figure.walk"
                    )
                        .font(.appCaption)
                        .foregroundStyle(p.reached ? Color.seaGlass : p.pct < 0 ? Color.warningRed : Color.textSecondary)
                    Spacer()
                    Text(String(german: "Start %.1f kg", p.start))
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            } else {
                Text(settings.targetWeightKg == nil
                     ? "Kein Zielgewicht gesetzt. Du kannst es unter Einstellungen → Tagesziel festlegen."
                     : "Noch nicht genug Gewichtsdaten.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.vertical, 8)
            }
        }
        .padding()
        .premiumCard()
    }
}
