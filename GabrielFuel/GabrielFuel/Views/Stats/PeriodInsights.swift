import SwiftUI

/// Phase 3A additional Stats cards — period-level analytics that complement the
/// existing chart + Bento glance grid. Grouped into one file the same way
/// BentoInsights groups its 4 sub-cards (one logical block per file).
///
/// All four cards take a pre-filtered `[LogEntry]` so they reuse whatever
/// time-range the user selected via TimeRangePicker.

// MARK: - Top Foods

/// Ranks the foods most-eaten in the period by total kcal contributed. Frequency
/// (entry count) is shown alongside because "most calories" and "most often"
/// aren't always the same food.
struct TopFoodsCard: View {
    let entries: [LogEntry]

    private struct Item {
        let name: String
        let totalKcal: Double
        let count: Int
    }

    private var items: [Item] {
        let grouped = Dictionary(grouping: entries, by: { $0.foodName })
        return grouped
            .map { (name, group) in
                Item(
                    name: name,
                    totalKcal: group.reduce(0) { $0 + $1.calories },
                    count: group.count
                )
            }
            .sorted { $0.totalKcal > $1.totalKcal }
    }

    private var topItems: [Item] { Array(items.prefix(5)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top-Lebensmittel")
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)

            if topItems.isEmpty {
                Text("Keine Logs im Zeitraum.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(topItems.enumerated()), id: \.offset) { idx, item in
                        row(rank: idx + 1, item: item)
                    }
                }
            }
        }
        .padding()
        .premiumCard()
    }

    private func row(rank: Int, item: Item) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.appNumericSm)
                .foregroundStyle(Color.textTertiary)
                .frame(width: 24, alignment: .leading)

            FoodThumbnail(foodName: item.name, mealContext: nil, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text("\(item.count)× geloggt")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }

            Spacer()

            Text("\(Int(item.totalKcal).formatted()) kcal")
                .font(.appNumericSm)
                .foregroundStyle(Color.textSecondary)
        }
    }
}

// MARK: - Meal Distribution

/// Horizontal stacked bar split by meal slot, showing what share of the period's
/// kcal each slot contributed. Uses MealType.pair colors so the legend reads the
/// same as the Home meal slots.
struct MealDistributionCard: View {
    let entries: [LogEntry]

    private struct Slice {
        let meal: MealType
        let kcal: Double
        let pct: Double
    }

    private var slices: [Slice] {
        let grouped = Dictionary(grouping: entries, by: { $0.mealType })
        let totals = MealType.allCases.map { meal -> (MealType, Double) in
            let kcal = grouped[meal]?.reduce(0) { $0 + $1.calories } ?? 0
            return (meal, kcal)
        }
        let grand = totals.reduce(0) { $0 + $1.1 }
        guard grand > 0 else { return [] }
        return totals.map { (meal, kcal) in
            Slice(meal: meal, kcal: kcal, pct: kcal / grand * 100)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mahlzeiten-Verteilung")
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)

            if slices.isEmpty {
                Text("Keine Logs im Zeitraum.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            } else {
                stackedBar
                legend
            }
        }
        .padding()
        .premiumCard()
    }

    private var stackedBar: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(slices.enumerated()), id: \.offset) { _, slice in
                    Rectangle()
                        .fill(slice.meal.pair.fg)
                        .frame(width: max(0, geo.size.width * (slice.pct / 100)))
                }
            }
        }
        .frame(height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(slices.enumerated()), id: \.offset) { _, slice in
                HStack(spacing: 8) {
                    Circle().fill(slice.meal.pair.fg).frame(width: 8, height: 8)
                    Text(slice.meal.rawValue)
                        .font(.appCaption)
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    Text("\(Int(slice.pct))%")
                        .font(.appNumericSm)
                        .foregroundStyle(Color.textSecondary)
                    Text("\(Int(slice.kcal).formatted()) kcal")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }
        }
    }
}

// MARK: - Week Comparison

/// Side-by-side delta of the current period vs the equivalent-length period
/// immediately before it. 7T → previous 7 days, 30T → previous 30 days, etc.
/// Custom ranges use their own length as the comparison window.
struct WeekComparisonCard: View {
    let allEntries: [LogEntry]
    let currentStart: Date
    let currentEnd: Date

    private var periodLengthDays: Int {
        let comps = Calendar.current.dateComponents([.day], from: DateHelper.startOfDay(currentStart), to: DateHelper.startOfDay(currentEnd))
        return max(1, (comps.day ?? 7) + 1)
    }

    private var previousStart: Date {
        Calendar.current.date(byAdding: .day, value: -periodLengthDays, to: DateHelper.startOfDay(currentStart)) ?? currentStart
    }

    private var previousEnd: Date {
        Calendar.current.date(byAdding: .day, value: -1, to: DateHelper.startOfDay(currentStart)) ?? currentStart
    }

    private struct PeriodStats {
        let avgKcal: Double
        let avgProtein: Double
        let avgCarbs: Double
        let avgFat: Double
        let daysLogged: Int
    }

    private func stats(start: Date, end: Date) -> PeriodStats {
        let inRange = allEntries.filter {
            $0.date >= DateHelper.startOfDay(start) && $0.date <= DateHelper.startOfDay(end)
        }
        let perDay = Dictionary(grouping: inRange) { Calendar.current.startOfDay(for: $0.date) }
        let days = perDay.count
        guard days > 0 else {
            return PeriodStats(avgKcal: 0, avgProtein: 0, avgCarbs: 0, avgFat: 0, daysLogged: 0)
        }
        let totals = inRange.reduce(into: (kcal: 0.0, p: 0.0, c: 0.0, f: 0.0)) { acc, e in
            acc.kcal += e.calories
            acc.p += e.protein ?? 0
            acc.c += e.carbs ?? 0
            acc.f += e.fat ?? 0
        }
        return PeriodStats(
            avgKcal: totals.kcal / Double(days),
            avgProtein: totals.p / Double(days),
            avgCarbs: totals.c / Double(days),
            avgFat: totals.f / Double(days),
            daysLogged: days
        )
    }

    var body: some View {
        let current = stats(start: currentStart, end: currentEnd)
        let previous = stats(start: previousStart, end: previousEnd)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Vergleich")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("\(periodLengthDays) Tage")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }

            if current.daysLogged == 0 && previous.daysLogged == 0 {
                Text("Noch keine Logs im Zeitraum oder Vorperiode.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            } else {
                VStack(spacing: 10) {
                    deltaRow(label: "Ø Kalorien", current: current.avgKcal, previous: previous.avgKcal, unit: "kcal", invertColors: false)
                    deltaRow(label: "Ø Protein", current: current.avgProtein, previous: previous.avgProtein, unit: "g", invertColors: false)
                    deltaRow(label: "Ø Kohlenhydrate", current: current.avgCarbs, previous: previous.avgCarbs, unit: "g", invertColors: false)
                    deltaRow(label: "Ø Fett", current: current.avgFat, previous: previous.avgFat, unit: "g", invertColors: false)
                    deltaRow(label: "Tage geloggt", current: Double(current.daysLogged), previous: Double(previous.daysLogged), unit: "", invertColors: false)
                }
            }
        }
        .padding()
        .premiumCard()
    }

    private func deltaRow(label: String, current: Double, previous: Double, unit: String, invertColors: Bool) -> some View {
        let delta = current - previous
        let pct: Double? = previous > 0 ? (delta / previous * 100) : nil
        // Arrow only fires when the percent change is genuinely material —
        // anything that rounds to 0% with a green arrow reads as a bug
        // ("+0%" up-arrow was a real user complaint). 1% threshold avoids
        // that without losing real signals.
        let significant = (pct.map { abs($0) >= 1 }) ?? false
        let trendUp = significant && delta > 0
        let trendDown = significant && delta < 0
        let symbol = trendUp ? "arrow.up" : (trendDown ? "arrow.down" : "minus")
        let tint: Color = significant ? Color.seaGlass : Color.textTertiary

        return HStack(spacing: 8) {
            Text(label)
                .font(.appBody)
                .foregroundStyle(Color.textPrimary)
            Spacer()
            Text("\(formatValue(current)) \(unit)".trimmingCharacters(in: .whitespaces))
                .font(.appNumericSm)
                .foregroundStyle(Color.textSecondary)
            HStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.appCaption.weight(.bold))
                if let pct, significant {
                    Text(String(format: "%+.0f%%", pct))
                        .font(.appCaption.monospacedDigit())
                }
            }
            .foregroundStyle(tint)
            .frame(width: 72, alignment: .trailing)
        }
    }

    private func formatValue(_ v: Double) -> String {
        // Days-logged is shown as an integer; macros & kcal as integers too (no
        // sub-gram precision adds value at this aggregation level).
        return "\(Int(v.rounded()))"
    }
}

// MARK: - Adherence

/// Days-logged out of total period days, plus a per-week breakdown. "Logged"
/// means ≥1 LogEntry on the day — same definition the streak counter uses.
struct AdherenceCard: View {
    let entries: [LogEntry]
    let startDate: Date
    let endDate: Date

    private struct WeekRow {
        let label: String
        let logged: Int
        let total: Int
    }

    private var totalDays: Int {
        let comps = Calendar.current.dateComponents([.day], from: DateHelper.startOfDay(startDate), to: DateHelper.startOfDay(endDate))
        return max(1, (comps.day ?? 0) + 1)
    }

    private var loggedDayCount: Int {
        let inRange = entries.filter {
            $0.date >= DateHelper.startOfDay(startDate) && $0.date <= DateHelper.startOfDay(endDate)
        }
        return Set(inRange.map { Calendar.current.startOfDay(for: $0.date) }).count
    }

    private var pct: Int {
        totalDays > 0 ? Int(Double(loggedDayCount) / Double(totalDays) * 100) : 0
    }

    private var weekRows: [WeekRow] {
        // Slice the period into ISO weeks (Mon-first) and report logged-days per week.
        var cal = Calendar(identifier: .iso8601)
        cal.firstWeekday = 2
        let s = DateHelper.startOfDay(startDate)
        let e = DateHelper.startOfDay(endDate)
        guard let span = cal.dateInterval(of: .weekOfYear, for: s) else { return [] }

        let loggedSet = Set(
            entries
                .filter { $0.date >= s && $0.date <= e }
                .map { cal.startOfDay(for: $0.date) }
        )

        var rows: [WeekRow] = []
        var cursor = span.start
        while cursor <= e {
            guard let weekEnd = cal.date(byAdding: .day, value: 6, to: cursor) else { break }
            let clampedStart = max(cursor, s)
            let clampedEnd = min(weekEnd, e)
            // Total days within the period AND within this ISO week
            var dayIter = clampedStart
            var totalInWeek = 0
            var loggedInWeek = 0
            while dayIter <= clampedEnd {
                totalInWeek += 1
                if loggedSet.contains(dayIter) { loggedInWeek += 1 }
                guard let next = cal.date(byAdding: .day, value: 1, to: dayIter) else { break }
                dayIter = next
            }
            let weekNum = cal.component(.weekOfYear, from: cursor)
            rows.append(WeekRow(label: "KW \(weekNum)", logged: loggedInWeek, total: totalInWeek))
            guard let nextWeek = cal.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = nextWeek
        }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Adhärenz")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("\(loggedDayCount) / \(totalDays) Tage")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(pct)")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                Text("%")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textSecondary)
            }

            if weekRows.count > 1 {
                VStack(spacing: 6) {
                    ForEach(Array(weekRows.enumerated()), id: \.offset) { _, row in
                        weekRow(row)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding()
        .premiumCard()
    }

    private func weekRow(_ row: WeekRow) -> some View {
        let ratio = row.total > 0 ? Double(row.logged) / Double(row.total) : 0
        return HStack(spacing: 10) {
            Text(row.label)
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .frame(width: 56, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.seaGlass.opacity(0.13))
                    Capsule()
                        .fill(Color.seaGlass)
                        .frame(width: max(2, geo.size.width * ratio))
                }
            }
            .frame(height: 6)

            Text("\(row.logged)/\(row.total)")
                .font(.appNumericSm)
                .foregroundStyle(Color.textSecondary)
                .frame(width: 40, alignment: .trailing)
        }
    }
}
