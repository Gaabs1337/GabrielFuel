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

// TileTint extracted to StatsTint.swift so the detail views can use the same
// per-category gradient identity their launching tile uses. Alias keeps this
// file's call-sites unchanged.
private typealias TileTint = StatsTint

// MARK: - Grid

/// Stats tab landing — Premium tile layout.
///
/// Layout:
///   Hero Kalorien tile (full-width, 48pt headline + sparkline)
///   2×2 grid of secondary tiles (Gewicht, Makros, häufigstes Food, Adhärenz)
///   Adaptive tile (full-width, if mode on)
///
/// Category colour is reserved for orientation and data marks. The neutral
/// surfaces, hairline border, and compact proportions keep the analytical
/// hierarchy calm instead of turning the grid into competing colour blocks.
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
                    AdaptiveTile(entries: entries, weights: weights, settings: settings)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Tile Chrome

/// Shared chrome keeps the analytical surface neutral. Category colour is an
/// orientation cue in the label and chart, not a full-card wash competing with
/// every other metric on the page.
private struct TileSurface<Content: View>: View {
    let tint: TileTint
    let label: String
    let minHeight: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint.base)
                    .frame(width: 5, height: 5)
                Text(label)
                    .font(.appPill)
                    .tracking(1.15)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }

            content()
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(Color.bgSecondary.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.22), lineWidth: 0.5)
                )
        )
    }
}

// MARK: - Hero Kalorien

private struct KalorienHeroTile: View {
    let entries: [LogEntry]
    let goal: Double

    /// 30 calendar days on a stable x-axis. Missing days remain nil: showing
    /// them as zero would turn an absent log into a fictional fasting day.
    private var dailyTotals: [Double?] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let perDay = Dictionary(grouping: entries) { cal.startOfDay(for: $0.date) }
        return (0..<30).reversed().map { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today),
                  let dayEntries = perDay[day], !dayEntries.isEmpty else { return nil }
            return dayEntries.reduce(0) { $0 + $1.calories }
        }
    }

    private var loggedAverage: Double {
        let logged = dailyTotals.compactMap { $0 }
        guard !logged.isEmpty else { return 0 }
        return logged.reduce(0, +) / Double(logged.count)
    }

    private var loggedDayCount: Int { dailyTotals.compactMap { $0 }.count }
    private var hasData: Bool { loggedDayCount > 0 }

    var body: some View {
        NavigationLink(value: StatsTileRoute.kalorien) {
            TileSurface(tint: .kalorien, label: "KALORIEN", minHeight: 150) {
                VStack(alignment: .leading, spacing: 4) {
                    if hasData {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            // Use .formatted() so the system locale supplies the
                            // thousand separator — German devices render
                            // "1.386" instead of bare "1386".
                            Text(Int(loggedAverage).formatted())
                                .font(.system(size: 44, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color.textPrimary)
                                .monospacedDigit()
                            Text("Ø kcal")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textSecondary)
                            Spacer(minLength: 0)
                        }
                        Text("\(loggedDayCount)/30 Tage geloggt · Ziel \(Int(goal).formatted()) kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Sparkline(values: dailyTotals, tint: TileTint.kalorien.labelColor, goal: goal)
                            .frame(height: 52)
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
    let values: [Double?]
    let tint: Color
    /// Optional dashed reference line (e.g. the kcal goal), kept inside the scale.
    var goal: Double? = nil

    var body: some View {
        GeometryReader { geo in
            let logged = values.compactMap { $0 } + (goal.map { [$0] } ?? [])
            let minV = logged.min() ?? 0
            let maxV = max(logged.max() ?? 1, 1)
            let range = max(maxV - minV, 1)
            let step = geo.size.width / max(CGFloat(values.count - 1), 1)

            Path { path in
                var continuesRun = false
                for (i, value) in values.enumerated() {
                    guard let value else {
                        continuesRun = false
                        continue
                    }
                    let x = CGFloat(i) * step
                    let y = geo.size.height - CGFloat((value - minV) / range) * geo.size.height
                    if continuesRun {
                        path.addLine(to: CGPoint(x: x, y: y))
                    } else {
                        path.move(to: CGPoint(x: x, y: y))
                    }
                    continuesRun = true
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .shadow(color: tint.opacity(0.55), radius: 4)

            if let goal {
                let y = geo.size.height - CGFloat((goal - minV) / range) * geo.size.height
                Path { path in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
                .stroke(Color.textTertiary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }

            Path { path in
                var index = 0
                while index < values.count {
                    while index < values.count, values[index] == nil { index += 1 }
                    guard index < values.count else { break }

                    let runStart = index
                    var points: [CGPoint] = []
                    while index < values.count, let value = values[index] {
                        points.append(CGPoint(
                            x: CGFloat(index) * step,
                            y: geo.size.height - CGFloat((value - minV) / range) * geo.size.height
                        ))
                        index += 1
                    }
                    guard let first = points.first, let last = points.last else { continue }
                    path.move(to: CGPoint(x: CGFloat(runStart) * step, y: geo.size.height))
                    path.addLine(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                    path.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                    path.closeSubpath()
                }
            }
            .fill(
                LinearGradient(
                    colors: [tint.opacity(0.35), tint.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                if let value {
                    let isLast = index == values.lastIndex(where: { $0 != nil })
                    Circle()
                        .fill(tint)
                        .frame(width: isLast ? 7 : 3.5, height: isLast ? 7 : 3.5)
                        .shadow(color: tint.opacity(isLast ? 0.9 : 0), radius: 5)
                        .position(
                            x: CGFloat(index) * step,
                            y: geo.size.height - CGFloat((value - minV) / range) * geo.size.height
                        )
                }
            }
        }
    }
}

// MARK: - Secondary Tiles

private struct GewichtTile: View {
    let weights: [WeightEntry]
    let settings: UserSettings

    private var sorted: [WeightEntry] { weights.sorted { $0.date < $1.date } }
    private var current: Double? { sorted.last?.weight }

    /// Weigh-ins of the last 30 days in order. Consecutive points (no gaps)
    /// so irregular weighing still reads as one line.
    private var recentWeights: [Double?] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        return sorted.filter { $0.date >= cutoff }.map { Optional($0.weight) }
    }

    private var delta30d: Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        // last(where:) on the ascending array = the entry closest to (but before)
        // the 30-day cutoff. first(where:) picked the OLDEST lifetime weigh-in,
        // so the "· 30 T" delta silently grew into an all-time delta.
        guard let baseline = sorted.last(where: { $0.date <= cutoff }),
              let latest = current else { return nil }
        return latest - baseline.weight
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
                    if recentWeights.count >= 2 {
                        Sparkline(values: recentWeights, tint: TileTint.gewicht.labelColor)
                            .frame(height: 30)
                            .padding(.top, 6)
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
        let cutoff = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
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
        let cutoff = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
        let recent = entries.filter { $0.date >= Calendar.current.startOfDay(for: cutoff) }
        let grouped = Dictionary(grouping: recent, by: { $0.foodName })
        let ranked = grouped.map { (name, group) -> (String, Double, Int) in
            (name, group.reduce(0) { $0 + $1.calories }, group.count)
        }
        .sorted {
            if $0.2 != $1.2 { return $0.2 > $1.2 }
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending
        }
        guard let first = ranked.first else { return nil }
        return (first.0, first.2)
    }

    var body: some View {
        TileSurface(tint: .food, label: "AM HÄUFIGSTEN", minHeight: 110) {
            if let top {
                HStack(alignment: .center, spacing: 12) {
                    // Premium trophy treatment: SF Symbol in a tinted circle
                    // chip so the rank-1 badge reads like the FoodThumbnail
                    // letter-tiles elsewhere in the app, not like a stray
                    // emoji glyph.
                    ZStack(alignment: .bottomTrailing) {
                        FoodThumbnail(foodName: top.name, size: 46)
                            .clipShape(Circle())
                        Text("🏆")
                            .font(.system(size: 14))
                            .offset(x: 4, y: 4)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        // Two lines + slight shrink: real food names ("Pasta gekocht",
                        // "Hähnchenbrust") truncated to "Pasta g…" on one line even
                        // though the 110-pt tile has vertical room to spare.
                        Text(top.name)
                            .font(.appHeadline)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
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
    let entries: [LogEntry]
    let weights: [WeightEntry]
    let settings: UserSettings

    @Query(sort: \WeeklyCheckin.date, order: .reverse)
    private var checkins: [WeeklyCheckin]

    private var latestTDEE: Double? {
        checkins.first(where: { $0.tdeeEstimate != nil })?.tdeeEstimate
            ?? settings.initialTDEE
    }

    private var targetStatus: (value: String, label: String)? {
        guard let goalRate = settings.weeklyRateKg else { return nil }
        if let target = settings.targetWeightKg,
           let latest = weights.max(by: { $0.date < $1.date })?.weight,
           AdaptiveAlgorithmService.hasReachedTarget(
               current: latest,
               target: target,
               goalRateKgPerWeek: goalRate
           ) {
            return ("Erreicht", "Zielstatus")
        }
        let trend = TrendWeightCalculator.computeTrend(weighings: weights)
        guard let trendToday = trend.last?.trend else { return nil }
        let trend14dAgo = TrendWeightCalculator.trendValue(daysAgo: 14, in: trend)
        let forecast = AdaptiveAlgorithmService.computeForecast(
            trendToday: trendToday,
            trend14dAgo: trend14dAgo,
            targetWeight: settings.targetWeightKg,
            goalRateKgPerWeek: goalRate,
            latestMeasuredWeight: weights.max(by: { $0.date < $1.date })?.weight,
            evidence: AdaptiveAlgorithmService.forecastEvidence(
                weighings: weights,
                logs: entries,
                trendPoints: trend
            ),
            measuredRateKgPerWeek: TrendWeightCalculator.robustRate(weighings: weights, endingAt: Date())?.kgPerWeek
        )
        switch forecast {
        case let .etaRange(window):
            let earliest = max(1, Int(floor(window.earliestWeeks)))
            let latest = max(earliest, Int(ceil(window.latestWeeks)))
            return ("\(earliest)–\(latest)", "Wochen bis Ziel")
        case .targetReached:
            return ("Erreicht", "Zielstatus")
        default:
            return nil
        }
    }

    var body: some View {
        TileSurface(tint: .adaptive, label: "ADAPTIVE", minHeight: 96) {
            HStack(alignment: .firstTextBaseline, spacing: 28) {
                statColumn(value: latestTDEE.map { Int($0).formatted() } ?? "—", label: "TDEE kcal")
                if let status = targetStatus {
                    statColumn(value: status.value, label: status.label)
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
