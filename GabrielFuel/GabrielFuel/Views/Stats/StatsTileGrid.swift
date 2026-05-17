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

/// Per-category brand tint. Each tile uses its `gradient` as background and
/// `labelColor` as the tile-label foreground so the pill reads on the tinted
/// surface without resorting to flat white. Picked to echo the MealSlot
/// palette — calorie/food/adherence/adaptive each get a sibling of an
/// existing meal tint so the visual language stays consistent app-wide.
private enum TileTint {
    case kalorien
    case gewicht
    case makros
    case food
    case adherence
    case adaptive

    var gradient: LinearGradient {
        LinearGradient(
            colors: [base.opacity(0.28), base.opacity(0.08)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Saturated base for the gradient. Pulled from the existing palette
    /// system where possible so dark-mode flips for free; one-off values
    /// (Kalorien orange, Adaptive gold) use UIColor.adaptive to match.
    var base: Color {
        switch self {
        case .kalorien:  return Color(UIColor.adaptive(light: "E08A6F", dark: "EFA38A"))
        case .gewicht:   return Color.seaGlass
        case .makros:    return Color(UIColor.adaptive(light: "5E6A8E", dark: "8090B0"))
        case .food:      return Color(UIColor.adaptive(light: "7B8048", dark: "9DA565"))
        case .adherence: return Color.seaGlass
        case .adaptive:  return Color(UIColor.adaptive(light: "B89968", dark: "D1B583"))
        }
    }

    /// Darker shade for the label pill so it reads against the gradient
    /// without falling back to plain seaGlass everywhere.
    var labelColor: Color {
        switch self {
        case .kalorien:  return Color(UIColor.adaptive(light: "8C4A33", dark: "F2C2B1"))
        case .gewicht:   return Color(UIColor.adaptive(light: "0A6E60", dark: "8AEED9"))
        case .makros:    return Color(UIColor.adaptive(light: "37425E", dark: "D5DCEA"))
        case .food:      return Color(UIColor.adaptive(light: "474B26", dark: "DFE3C2"))
        case .adherence: return Color(UIColor.adaptive(light: "0A6E60", dark: "8AEED9"))
        case .adaptive:  return Color(UIColor.adaptive(light: "6B563A", dark: "EFE0C2"))
        }
    }
}

// MARK: - Grid

/// Stats tab landing — Premium tile layout.
///
/// Layout:
///   Hero Kalorien tile (full-width, 48pt headline + sparkline)
///   2×2 grid of secondary tiles (Gewicht, Makros, #1 Food, Adhärenz)
///   Adaptive tile (full-width, if mode on)
///
/// Each tile uses a category-tinted gradient matching the MealSlot pattern,
/// a glass-edge hairline border, and proportions tuned so the page fills the
/// available vertical space without scroll on standard iPhones.
struct StatsTileGrid: View {
    let entries: [LogEntry]
    let weights: [WeightEntry]
    let settings: UserSettings

    var body: some View {
        VStack(spacing: 12) {
            KalorienHeroTile(entries: entries, goal: settings.dailyCalorieGoal)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 12
            ) {
                NavigationLink(value: StatsTileRoute.gewicht) {
                    GewichtTile(weights: weights, settings: settings)
                }
                .buttonStyle(.plain)

                NavigationLink(value: StatsTileRoute.makros) {
                    MakrosTile(entries: entries)
                }
                .buttonStyle(.plain)

                NavigationLink(value: StatsTileRoute.lebensmittel) {
                    TopFoodTile(entries: entries)
                }
                .buttonStyle(.plain)

                NavigationLink(value: StatsTileRoute.adherence) {
                    AdhärenzTile(entries: entries)
                }
                .buttonStyle(.plain)
            }

            if settings.adaptiveModeEnabled {
                NavigationLink(value: StatsTileRoute.adaptive) {
                    AdaptiveTile(weights: weights, settings: settings)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Tile Chrome

/// Shared chrome that gives every tile the same gradient + glass border so
/// individual tile views only have to focus on their content.
private struct TileSurface<Content: View>: View {
    let tint: TileTint
    let label: String
    let minHeight: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.appPill)
                .tracking(1.4)
                .foregroundStyle(tint.labelColor)

            content()
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(tint.gradient)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.4), lineWidth: 0.5)
                )
        )
    }
}

// MARK: - Hero Kalorien

private struct KalorienHeroTile: View {
    let entries: [LogEntry]
    let goal: Double

    /// 30-day daily kcal totals for the sparkline. Missing days fall to 0
    /// so the line has a continuous x-axis instead of skipping holes.
    private var dailyTotals: [Double] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let perDay = Dictionary(grouping: entries) { cal.startOfDay(for: $0.date) }
        return (0..<30).reversed().map { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return 0 }
            return perDay[day]?.reduce(0) { $0 + $1.calories } ?? 0
        }
    }

    private var loggedAverage: Double {
        let nonZero = dailyTotals.filter { $0 > 0 }
        guard !nonZero.isEmpty else { return 0 }
        return nonZero.reduce(0, +) / Double(nonZero.count)
    }

    private var hasData: Bool { dailyTotals.contains { $0 > 0 } }

    var body: some View {
        NavigationLink(value: StatsTileRoute.kalorien) {
            TileSurface(tint: .kalorien, label: "KALORIEN", minHeight: 150) {
                VStack(alignment: .leading, spacing: 4) {
                    if hasData {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(Int(loggedAverage))")
                                .font(.system(size: 44, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color.textPrimary)
                                .monospacedDigit()
                            Text("Ø kcal")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textSecondary)
                            Spacer(minLength: 0)
                        }
                        Text("30 Tage · Ziel \(Int(goal)) kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)

                        Sparkline(values: dailyTotals, tint: TileTint.kalorien.labelColor)
                            .frame(height: 38)
                            .padding(.top, 8)
                    } else {
                        Text("—")
                            .font(.system(size: 44, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.textTertiary)
                        Text("Noch keine Logs")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Smoothed line with a soft gradient fill underneath. Used on the Kalorien
/// hero tile; could be reused on any future Spark-tile.
private struct Sparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let minV = values.min() ?? 0
            let maxV = max(values.max() ?? 1, 1)
            let range = max(maxV - minV, 1)
            let step = geo.size.width / max(CGFloat(values.count - 1), 1)

            Path { path in
                guard let first = values.first else { return }
                let firstY = geo.size.height - CGFloat((first - minV) / range) * geo.size.height
                path.move(to: CGPoint(x: 0, y: firstY))
                for (i, v) in values.enumerated().dropFirst() {
                    let x = CGFloat(i) * step
                    let y = geo.size.height - CGFloat((v - minV) / range) * geo.size.height
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

            Path { path in
                guard let first = values.first else { return }
                let firstY = geo.size.height - CGFloat((first - minV) / range) * geo.size.height
                path.move(to: CGPoint(x: 0, y: geo.size.height))
                path.addLine(to: CGPoint(x: 0, y: firstY))
                for (i, v) in values.enumerated().dropFirst() {
                    let x = CGFloat(i) * step
                    let y = geo.size.height - CGFloat((v - minV) / range) * geo.size.height
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                path.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: [tint.opacity(0.35), tint.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }
}

// MARK: - Secondary Tiles

private struct GewichtTile: View {
    let weights: [WeightEntry]
    let settings: UserSettings

    private var sorted: [WeightEntry] { weights.sorted { $0.date < $1.date } }
    private var current: Double? { sorted.last?.weight }

    private var delta30d: Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        guard let oldest = sorted.first(where: { $0.date <= cutoff }),
              let latest = current else { return nil }
        return latest - oldest.weight
    }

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
        TileSurface(tint: .gewicht, label: "GEWICHT", minHeight: 110) {
            VStack(alignment: .leading, spacing: 4) {
                if let w = current {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%.1f", w))
                            .font(.appNumericLg)
                            .foregroundStyle(Color.textPrimary)
                        Text("kg")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                    }
                    if arrowShown, let d = delta30d {
                        HStack(spacing: 3) {
                            Image(systemName: d < 0 ? "arrow.down" : "arrow.up")
                            Text(String(format: "%.1f kg · 30 T", abs(d)))
                        }
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(arrowColor)
                    } else {
                        Text("aktuell")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                } else {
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
}

private struct MakrosTile: View {
    let entries: [LogEntry]

    private struct Totals {
        let p: Double, c: Double, f: Double
        var pKcal: Double { p * 4 }
        var cKcal: Double { c * 4 }
        var fKcal: Double { f * 9 }
        var totalKcal: Double { pKcal + cKcal + fKcal }
    }

    private var totals: Totals? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let recent = entries.filter { $0.date >= Calendar.current.startOfDay(for: cutoff) }
        let p = recent.reduce(0) { $0 + ($1.protein ?? 0) }
        let c = recent.reduce(0) { $0 + ($1.carbs ?? 0) }
        let f = recent.reduce(0) { $0 + ($1.fat ?? 0) }
        // Average per day across logged days
        let byDay = Dictionary(grouping: recent) { Calendar.current.startOfDay(for: $0.date) }
        let days = max(byDay.count, 1)
        guard p + c + f > 0 else { return nil }
        return Totals(p: p / Double(days), c: c / Double(days), f: f / Double(days))
    }

    var body: some View {
        TileSurface(tint: .makros, label: "MAKROS", minHeight: 110) {
            if let t = totals {
                VStack(alignment: .leading, spacing: 10) {
                    // Prominent stacked bar — the visual storytelling. Heights
                    // proportional to kcal contribution so 50g fat correctly
                    // out-scales 50g protein. 14pt tall so it reads from arm's
                    // length, not the 6pt sliver the previous version had.
                    GeometryReader { geo in
                        let total = max(t.totalKcal, 1)
                        let pW = CGFloat(t.pKcal / total) * geo.size.width
                        let cW = CGFloat(t.cKcal / total) * geo.size.width
                        let fW = geo.size.width - pW - cW
                        HStack(spacing: 1) {
                            Rectangle().fill(Macro.protein.pair.fg).frame(width: pW)
                            Rectangle().fill(Macro.carbs.pair.fg).frame(width: cW)
                            Rectangle().fill(Macro.fat.pair.fg).frame(width: max(0, fW))
                        }
                    }
                    .frame(height: 14)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                    // Single readable line with all three values — replaces
                    // the cramped 3-row mini-table that was the failure mode
                    // in the first pass.
                    HStack(spacing: 0) {
                        Text("P ")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        Text("\(Int(t.p))g")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Macro.protein.pair.fg)
                        Text("  ·  K ")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        Text("\(Int(t.c))g")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Macro.carbs.pair.fg)
                        Text("  ·  F ")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        Text("\(Int(t.f))g")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Macro.fat.pair.fg)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                    Text("Ø pro Tag · 30 T")
                        .font(.appPill).tracking(0.4)
                        .foregroundStyle(Color.textTertiary)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("—")
                        .font(.appNumericLg)
                        .foregroundStyle(Color.textTertiary)
                    Text("Keine Makros geloggt")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
    }
}

private struct TopFoodTile: View {
    let entries: [LogEntry]

    private var top: (name: String, count: Int)? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let recent = entries.filter { $0.date >= Calendar.current.startOfDay(for: cutoff) }
        let grouped = Dictionary(grouping: recent, by: { $0.foodName })
        let ranked = grouped.map { (name, group) -> (String, Double, Int) in
            (name, group.reduce(0) { $0 + $1.calories }, group.count)
        }
        .sorted { $0.1 > $1.1 }
        guard let first = ranked.first else { return nil }
        return (first.0, first.2)
    }

    var body: some View {
        TileSurface(tint: .food, label: "#1 FOOD", minHeight: 110) {
            if let top {
                HStack(alignment: .center, spacing: 12) {
                    // Premium trophy treatment: SF Symbol in a tinted circle
                    // chip so the rank-1 badge reads like the FoodThumbnail
                    // letter-tiles elsewhere in the app, not like a stray
                    // emoji glyph.
                    ZStack {
                        Circle()
                            .fill(TileTint.food.labelColor.opacity(0.15))
                            .frame(width: 44, height: 44)
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(TileTint.food.labelColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(top.name)
                            .font(.appHeadline)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(1)
                        Text("\(top.count)× · 30 T")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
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
}

private struct AdhärenzTile: View {
    let entries: [LogEntry]

    /// Boolean per day in the last 7 (oldest → today) — true if the day had
    /// at least one log. Drives both the headline count and the dot row.
    private var last7Days: [Bool] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let loggedSet = Set(entries.map { cal.startOfDay(for: $0.date) })
        return (0..<7).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return loggedSet.contains(day)
        }
    }

    private var loggedDays: Int { last7Days.filter { $0 }.count }

    var body: some View {
        TileSurface(tint: .adherence, label: "ADHÄRENZ", minHeight: 110) {
            VStack(alignment: .leading, spacing: 6) {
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

                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(last7Days[i] ? Color.seaGlass : Color.seaGlass.opacity(0.18))
                            .frame(height: 6)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

private struct AdaptiveTile: View {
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
        TileSurface(tint: .adaptive, label: "ADAPTIVE", minHeight: 96) {
            HStack(alignment: .firstTextBaseline, spacing: 28) {
                statColumn(value: latestTDEE.map { "\(Int($0))" } ?? "—", label: "TDEE kcal")
                if let w = weeksToTarget {
                    statColumn(value: "\(w)", label: "Wochen bis Ziel")
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func statColumn(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.appNumericLg)
                .foregroundStyle(Color.textPrimary)
            Text(label)
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
    }
}
