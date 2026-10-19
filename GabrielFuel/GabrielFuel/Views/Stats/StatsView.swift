import SwiftUI
import SwiftData

/// Stats tab — Wave-3 tile-grid redesign (Yazio-style).
///
/// Layout:
///   Hero header → hero insight (single most notable fact) → 2-column tile grid
///   → tap any tile to push detail
///
/// Each tile shows a single headline value answering the most-likely "what's
/// my state right now" question for its category. Drill-down via NavigationLink
/// to a focused detail view with its own TimeRange picker and the deeper cards.
struct StatsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var weightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Statistiken")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                        Text("Dein Verlauf auf einen Blick")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
                    .padding(.bottom, 2)

                    if let insight = StatsHeroInsight.compute(
                        entries: entries,
                        weights: weightEntries,
                        checkins: checkins,
                        settings: currentSettings
                    ) {
                        StatsHeroInsightCard(insight: insight)
                    }

                    StatsTileGrid(
                        entries: entries,
                        weights: weightEntries,
                        settings: currentSettings
                    )
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 0)
            }
            .navigationDestination(for: StatsTileRoute.self) { route in
                StatsDetailRouter(route: route)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
        }
    }
}

// MARK: - Hero insight

/// The single most notable fact right now, picked by priority:
/// adaptive adjustment this week → trend-weight movement → logging streak →
/// 7-day average. Answers "what changed?" before the user scans any tile.
struct StatsHeroInsight: Equatable {
    let icon: String
    let headline: String
    let context: String

    static func compute(
        entries: [LogEntry],
        weights: [WeightEntry],
        checkins: [WeeklyCheckin],
        settings: UserSettings
    ) -> StatsHeroInsight? {
        let cal = Calendar.current

        // 1. Fresh adaptive adjustment (applied/edited within the last 8 days).
        if settings.adaptiveModeEnabled,
           let latest = checkins.first(where: { $0.status == .applied || $0.status == .edited }),
           let applied = latest.appliedTarget,
           cal.dateComponents([.day], from: latest.date, to: Date()).day ?? 99 <= 8 {
            let delta = Int((applied - latest.oldTarget).rounded())
            if delta != 0 {
                return StatsHeroInsight(
                    icon: delta > 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill",
                    headline: "Ziel angepasst: \(delta > 0 ? "+" : "")\(delta) kcal",
                    context: "Adaptiver Check-in — neues Tagesziel \(Int(applied)) kcal."
                )
            }
        }

        // 2. Trend-weight movement over the last week (needs ≥5 weighings).
        let trend = TrendWeightCalculator.computeTrend(weighings: weights)
        if let last = trend.last,
           let weekAgo = trend.last(where: {
               cal.dateComponents([.day], from: $0.date, to: last.date).day ?? 0 >= 6
           }) {
            let change = last.trend - weekAgo.trend
            if abs(change) >= 0.1 {
                let formatted = String(format: "%+.1f kg", change).replacingOccurrences(of: ".", with: ",")
                return StatsHeroInsight(
                    icon: "chart.line.uptrend.xyaxis",
                    headline: "Trendgewicht \(formatted)",
                    context: "Veränderung der letzten 7 Tage — Tagesschwankungen geglättet."
                )
            }
        }

        // 3. Logging streak (≥3 consecutive days incl. today or yesterday).
        let loggedDays = Set(entries.map { cal.startOfDay(for: $0.date) })
        var streak = 0
        var cursor = cal.startOfDay(for: Date())
        if !loggedDays.contains(cursor) {
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        while loggedDays.contains(cursor) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        if streak >= 3 {
            return StatsHeroInsight(
                icon: "flame.fill",
                headline: "\(streak) Tage am Stück geloggt",
                context: "Konstanz schlägt Perfektion — genau so füttert man den Algorithmus."
            )
        }

        // 4. Fallback: 7-day average vs goal.
        let weekStart = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date())) ?? Date()
        let recent = entries.filter { $0.date >= weekStart }
        let daysWithData = Set(recent.map { cal.startOfDay(for: $0.date) }).count
        guard daysWithData >= 2 else { return nil }
        let avg = NutritionCalculator.totalCalories(from: recent) / Double(daysWithData)
        let goal = settings.dailyCalorieGoal
        let context = goal > 0
            ? "Ziel: \(Int(goal)) kcal — Ø über \(daysWithData) geloggte Tage."
            : "Ø über \(daysWithData) geloggte Tage."
        return StatsHeroInsight(
            icon: "gauge.with.needle",
            headline: "Ø \(Int(avg.rounded())) kcal pro Tag",
            context: context
        )
    }
}

struct StatsHeroInsightCard: View {
    let insight: StatsHeroInsight

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: insight.icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.seaGlass)
                .frame(width: 44, height: 44)
                .background(Color.seaGlass.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(insight.headline)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Text(insight.context)
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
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
