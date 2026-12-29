import SwiftUI
import Charts
import SwiftData

// MARK: - Heatmap Calendar

/// GitHub-style heatmap of the selected period. Each cell = 1 day, coloured by
/// how close the day's logged kcal landed to the user's daily goal. Reads the
/// same time-range filter as the rest of the Stats tab, so a 7-day filter
/// produces a single row, a 90-day filter produces ~13 rows.
struct HeatmapCalendarCard: View {
    let entries: [LogEntry]
    let goal: Double
    let startDate: Date
    let endDate: Date
    @Environment(\.openStatsDay) private var openStatsDay

    /// One cell of the heatmap grid. `kcal == nil` means "outside the selected
    /// range" (leading padding before startDate's weekday). The renderer treats
    /// nil cells as invisible spacers so the grid stays Mon-first aligned.
    private struct Cell: Identifiable {
        let id: Int
        let date: Date?
        let kcal: Double?
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.firstWeekday = 2
        return c
    }

    /// Day-keyed total kcal lookup, computed once per render.
    private var dailyTotals: [Date: Double] {
        var out: [Date: Double] = [:]
        for e in entries {
            let day = calendar.startOfDay(for: e.date)
            out[day, default: 0] += e.calories
        }
        return out
    }

    private var cells: [Cell] {
        let s = calendar.startOfDay(for: startDate)
        let e = calendar.startOfDay(for: endDate)
        // Pad leading cells so the grid starts on Monday. weekday: 1=Sun, 2=Mon, ...
        let firstWeekday = calendar.component(.weekday, from: s)
        let leadingPad = firstWeekday == 1 ? 6 : (firstWeekday - 2)

        var result: [Cell] = []
        for i in 0..<leadingPad {
            result.append(Cell(id: -(i + 1), date: nil, kcal: nil))
        }
        let totals = dailyTotals
        var cursor = s
        var idx = 0
        while cursor <= e {
            let kcal = totals[cursor]
            result.append(Cell(id: idx, date: cursor, kcal: kcal))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
            idx += 1
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Heatmap")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("Tagesziel-Erreichung")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }

            weekdayHeader

            grid

            legend
        }
        .padding()
        .premiumCard()
    }

    private var weekdayHeader: some View {
        HStack(spacing: 4) {
            ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { d in
                Text(d)
                    .font(.appPill).tracking(0.4)
                    .foregroundStyle(Color.textTertiary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var grid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7),
            spacing: 4
        ) {
            ForEach(cells) { cell in
                cellView(cell)
            }
        }
    }

    @ViewBuilder
    private func cellView(_ cell: Cell) -> some View {
        if cell.date == nil {
            Rectangle().fill(Color.clear).aspectRatio(1, contentMode: .fit)
        } else {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(cellColor(kcal: cell.kcal))
                .aspectRatio(1, contentMode: .fit)
                .contentShape(Rectangle())
                .onTapGesture {
                    if let date = cell.date, date <= Date() { openStatsDay?(date) }
                }
                .accessibilityAddTraits(.isButton)
        }
    }

    /// Goal-relative colour ramp. Empty days → neutral tint; under-goal → green
    /// at scaled opacity; on-target (±10%) → full seaGlass; over-goal → warningRed.
    /// Falls back to a single neutral tint when goal is 0 (user hasn't set one
    /// yet) since adherence is undefined.
    private func cellColor(kcal: Double?) -> Color {
        guard let k = kcal, k > 0 else { return Color.themeBorder.opacity(0.25) }
        guard goal > 0 else { return Color.seaGlass.opacity(0.45) }
        let ratio = k / goal
        if ratio > DayGoalWindow.upper {
            return Color.warningRed.opacity(min(0.45 + (ratio - DayGoalWindow.upper) * 0.5, 0.95))
        } else if ratio >= DayGoalWindow.lower {
            return Color.seaGlass
        } else {
            // 0..0.9 → 0.2..0.85 opacity ramp so even small logs are visible.
            let op = 0.20 + (ratio / 0.90) * 0.65
            return Color.seaGlass.opacity(op)
        }
    }

    private var legend: some View {
        HStack(spacing: 8) {
            legendChip(Color.themeBorder.opacity(0.25), "Kein Log")
            legendChip(Color.seaGlass.opacity(0.45), "< Ziel")
            legendChip(Color.seaGlass, "Im Ziel")
            legendChip(Color.warningRed.opacity(0.7), "> Ziel")
        }
        .font(.appPill).tracking(0.4)
        .foregroundStyle(Color.textTertiary)
    }

    private func legendChip(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }
}

// MARK: - TDEE History

/// Line chart of the adaptive algorithm's TDEE estimates over time, one point
/// per `WeeklyCheckin` that has a non-nil `tdeeEstimate`. Surfaces how the
/// user's energy expenditure has drifted week-over-week — the kind of view
/// MacroFactor charges $80/year for.
///
/// Only relevant when adaptive mode is on; the caller gates rendering. Shows a
/// "brauche mindestens 2 Check-ins" placeholder until we have enough data to
/// connect a line.
struct TDEEHistoryCard: View {
    @Query(sort: \WeeklyCheckin.date, order: .forward) private var checkins: [WeeklyCheckin]
    let startDate: Date
    let endDate: Date

    private var points: [WeeklyCheckin] {
        checkins.filter {
            $0.tdeeEstimate != nil && DateHelper.isInDayRange($0.date, from: startDate, to: endDate)
        }
    }

    private var latestTDEE: Double? { points.last?.tdeeEstimate }
    private var firstTDEE: Double? { points.first?.tdeeEstimate }
    private var deltaSincePeriodStart: Double? {
        guard let first = firstTDEE, let last = latestTDEE else { return nil }
        return last - first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("TDEE-Verlauf")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                if let latest = latestTDEE {
                    Text("\(Energy.text(latest)) aktuell")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }

            if let delta = deltaSincePeriodStart, points.count >= 2 {
                Text(formattedDelta(delta))
                    .font(.appCaption)
                    .foregroundStyle(delta == 0 ? Color.textTertiary : Color.seaGlass)
            }

            if points.count < 2 {
                Text("Brauche mindestens 2 Check-ins im Zeitraum.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            } else {
                chart
            }
        }
        .padding()
        .premiumCard()
    }

    private var chart: some View {
        Chart {
            ForEach(points, id: \.id) { ck in
                if let tdee = ck.tdeeEstimate {
                    LineMark(
                        x: .value("Check-in", ck.date, unit: .day),
                        y: .value("TDEE", Energy.value(tdee))
                    )
                    .foregroundStyle(Color.seaGlass)
                    .interpolationMethod(.monotone)

                    PointMark(
                        x: .value("Check-in", ck.date, unit: .day),
                        y: .value("TDEE", Energy.value(tdee))
                    )
                    .foregroundStyle(Color.seaGlass)
                }
            }
        }
        .chartYScale(domain: yDomain)
        .frame(height: 160)
        .chartXAxis {
            YearAwareAxis(
                from: points.first?.date ?? Date(),
                to: points.last?.date ?? Date(),
                stride: .weekOfYear,
                count: max(1, points.count / 6)
            ).marks()
        }
    }

    /// Padded Y range — TDEE rarely shifts by more than ±300 kcal so a
    /// 0-to-3000 default collapses the line into a flat band at the top.
    private var yDomain: ClosedRange<Double> {
        let values = points.compactMap { $0.tdeeEstimate }
        guard let lo = values.min(), let hi = values.max() else { return 1500...3000 }
        let padding = max(100.0, (hi - lo) * 0.25)
        return Energy.value(lo - padding)...Energy.value(hi + padding)
    }

    private func formattedDelta(_ delta: Double) -> String {
        let prefix = delta >= 0 ? "+" : ""
        return "\(prefix)\(Energy.text(delta)) seit Periodenbeginn"
    }
}
