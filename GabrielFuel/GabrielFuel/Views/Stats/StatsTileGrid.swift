import SwiftUI
import SwiftData

// MARK: - Tile Identity

/// Routes a tile tap to its detail view. Carried as a NavigationLink value so
/// the same StatsTileGrid can host different destinations without a wall of
/// `if let` checks in every tile.
enum StatsTileRoute: Hashable {
    case kalorien
    case gewicht
    case makros
    case lebensmittel
    case adherence
    case adaptive
}

// MARK: - Grid

/// Stats tab landing. 2-column tile grid where each tile shows the single most
/// important headline for its category, and tap pushes the matching detail
/// view. Replaces the chip-picker design — chips kept lateral navigation cheap
/// but never gave the user a "what's my state right now" answer without a tap.
struct StatsTileGrid: View {
    let entries: [LogEntry]
    let weights: [WeightEntry]
    let settings: UserSettings

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
            spacing: 12
        ) {
            tile(.kalorien)  { KalorienTileContent(entries: entries) }
            tile(.gewicht)   { GewichtTileContent(weights: weights, settings: settings) }
            tile(.makros)    { MakrosTileContent(entries: entries) }
            tile(.lebensmittel) { TopFoodTileContent(entries: entries) }
            tile(.adherence) { AdherenceTileContent(entries: entries) }
            if settings.adaptiveModeEnabled {
                // Adaptive tile is full-width so the TDEE + ETA pair has room
                // to breathe — half-width truncates "ETA 20 Wochen" on iPhone.
                tile(.adaptive, fullWidth: true) {
                    AdaptiveTileContent(weights: weights, settings: settings)
                }
            }
        }
    }

    @ViewBuilder
    private func tile<Content: View>(
        _ route: StatsTileRoute,
        fullWidth: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        let label = labelFor(route)
        let view = StatsTile(label: label, route: route, content: content)
        if fullWidth {
            view.gridCellColumns(2)
        } else {
            view
        }
    }

    private func labelFor(_ route: StatsTileRoute) -> String {
        switch route {
        case .kalorien:     return "KALORIEN"
        case .gewicht:      return "GEWICHT"
        case .makros:       return "MAKROS"
        case .lebensmittel: return "#1 FOOD"
        case .adherence:    return "ADHÄRENZ"
        case .adaptive:     return "ADAPTIVE"
        }
    }
}

// MARK: - Tile chrome

/// Reusable tile container. Each tile has the same chrome (label + premium
/// card background + tap target) but supplies its own content view.
private struct StatsTile<Content: View>: View {
    let label: String
    let route: StatsTileRoute
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 8) {
                Text(label)
                    .font(.appPill)
                    .tracking(1.2)
                    .foregroundStyle(Color.seaGlass)
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
            .padding(14)
            .premiumCard()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tile contents

private struct KalorienTileContent: View {
    let entries: [LogEntry]

    /// Ø kcal over last 30 days, counting only days that actually had logs so
    /// missed days don't drag the average to a misleading low number.
    private var average: Double {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let recent = entries.filter { $0.date >= Calendar.current.startOfDay(for: cutoff) }
        let byDay = Dictionary(grouping: recent) { Calendar.current.startOfDay(for: $0.date) }
        guard !byDay.isEmpty else { return 0 }
        let totals = byDay.values.map { day in day.reduce(0.0) { $0 + $1.calories } }
        return totals.reduce(0, +) / Double(totals.count)
    }

    private var hasData: Bool { !entries.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if hasData {
                Text("\(Int(average))")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                Text("Ø kcal · 30 T")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            } else {
                Text("—")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textTertiary)
                Text("Noch keine Logs")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }
}

private struct GewichtTileContent: View {
    let weights: [WeightEntry]
    let settings: UserSettings

    private var sorted: [WeightEntry] { weights.sorted { $0.date < $1.date } }
    private var current: Double? { sorted.last?.weight }

    /// Delta over the last 30 days. Returns nil if we don't have a weight
    /// entry at least ~30 days old — early users get just the current weight
    /// without an arrow, which is honest about the unknown trend.
    private var delta30d: Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        guard let oldest = sorted.first(where: { $0.date <= cutoff }),
              let latest = current else { return nil }
        return latest - oldest.weight
    }

    /// Only render the arrow when the magnitude is meaningful (>1 kg) — small
    /// fluctuations are noise and the arrow would be misleading.
    private var arrowShown: Bool {
        guard let d = delta30d else { return false }
        return abs(d) > 1.0
    }

    private var arrowColor: Color {
        guard let d = delta30d else { return Color.textTertiary }
        let mode = settings.goalMode ?? .maintain
        return GoalMode.trendIsPositive(delta: d, mode: mode) ? Color.seaGlass : Color.warningRed
    }

    var body: some View {
        if let w = current {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.1f", w))
                        .font(.appNumericLg)
                        .foregroundStyle(Color.textPrimary)
                    Text("kg")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                    if arrowShown, let d = delta30d {
                        Spacer(minLength: 4)
                        HStack(spacing: 2) {
                            Image(systemName: d < 0 ? "arrow.down" : "arrow.up")
                            Text(String(format: "%.1f", abs(d)))
                        }
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(arrowColor)
                    }
                }
                Text(arrowShown ? "Trend 30 T" : "aktuell")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("—")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textTertiary)
                Text("Keine Wiegung")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }
}

private struct MakrosTileContent: View {
    let entries: [LogEntry]

    private struct Pcts: Equatable {
        let p: Int, c: Int, f: Int
    }

    /// 30-day macro distribution as kcal-shares (Atwater 4/4/9). Returns nil
    /// when there's no macro data in the period.
    private var pcts: Pcts? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let recent = entries.filter { $0.date >= Calendar.current.startOfDay(for: cutoff) }
        let pKcal = recent.reduce(0) { $0 + ($1.protein ?? 0) * 4 }
        let cKcal = recent.reduce(0) { $0 + ($1.carbs ?? 0) * 4 }
        let fKcal = recent.reduce(0) { $0 + ($1.fat ?? 0) * 9 }
        let total = pKcal + cKcal + fKcal
        guard total > 0 else { return nil }
        return Pcts(
            p: Int((pKcal / total * 100).rounded()),
            c: Int((cKcal / total * 100).rounded()),
            f: Int((fKcal / total * 100).rounded())
        )
    }

    var body: some View {
        if let pcts {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    macroChip(letter: "P", pct: pcts.p, color: Macro.protein.pair.fg)
                    macroChip(letter: "K", pct: pcts.c, color: Macro.carbs.pair.fg)
                    macroChip(letter: "F", pct: pcts.f, color: Macro.fat.pair.fg)
                }
                Text("Verteilung · 30 T")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("—")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textTertiary)
                Text("Keine Makros geloggt")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }

    private func macroChip(letter: String, pct: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(letter) \(pct)%")
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .monospacedDigit()
        }
    }
}

private struct TopFoodTileContent: View {
    let entries: [LogEntry]

    private var top: (name: String, count: Int)? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let recent = entries.filter { $0.date >= Calendar.current.startOfDay(for: cutoff) }
        let grouped = Dictionary(grouping: recent, by: { $0.foodName })
        // Rank by total kcal contributed, not raw count — a single big lunch
        // shouldn't be overshadowed by 10× coffee logs. User explicitly asked
        // for "#1 Food" not "most frequent", so kcal-share is the right
        // signal.
        let ranked = grouped.map { (name, group) -> (String, Double, Int) in
            (name, group.reduce(0) { $0 + $1.calories }, group.count)
        }
        .sorted { $0.1 > $1.1 }
        guard let first = ranked.first else { return nil }
        return (first.0, first.2)
    }

    var body: some View {
        if let top {
            HStack(spacing: 10) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.seaGlass)
                VStack(alignment: .leading, spacing: 2) {
                    Text(top.name)
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    Text("\(top.count)× geloggt · 30 T")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("—")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textTertiary)
                Text("Noch nichts geloggt")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }
}

private struct AdherenceTileContent: View {
    let entries: [LogEntry]

    /// Days in the last 7 (including today) that had at least one log entry.
    private var loggedDays: Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let recentDays = (0..<7).compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        let loggedSet = Set(entries.map { cal.startOfDay(for: $0.date) })
        return recentDays.filter { loggedSet.contains($0) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text("\(loggedDays)")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                Text("/ 7")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            }
            Text("Tage geloggt")
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
    }
}

private struct AdaptiveTileContent: View {
    let weights: [WeightEntry]
    let settings: UserSettings

    @Query(sort: \WeeklyCheckin.date, order: .reverse)
    private var checkins: [WeeklyCheckin]

    private var latestTDEE: Double? {
        checkins.first(where: { $0.tdeeEstimate != nil })?.tdeeEstimate
            ?? settings.initialTDEE
    }

    private var weeksToTarget: Int? {
        let trend = TrendWeightCalculator.computeTrend(weighings: weights)
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date()) ?? Date()
        guard let trendToday = trend.last?.trend,
              let goalRate = settings.weeklyRateKg else { return nil }
        let trend14dAgo = trend.last(where: { $0.date <= cutoff14d })?.trend
        let forecast = AdaptiveAlgorithmService.computeForecast(
            trendToday: trendToday,
            trend14dAgo: trend14dAgo,
            targetWeight: settings.targetWeightKg,
            goalRateKgPerWeek: goalRate
        )
        if case let .eta(weeks, _) = forecast { return Int(weeks.rounded()) }
        return nil
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(latestTDEE.map { "\(Int($0))" } ?? "—")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                Text("TDEE kcal")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
            if let w = weeksToTarget {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(w)")
                        .font(.appNumericLg)
                        .foregroundStyle(Color.textPrimary)
                    Text("Wochen bis Ziel")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
