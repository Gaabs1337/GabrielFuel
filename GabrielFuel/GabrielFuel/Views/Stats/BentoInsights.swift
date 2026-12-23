import SwiftUI

/// Compact 2x2 bento grid of glance-stats that replaces the long InsightsView panel
/// in the Stats redesign. The four cards (Streak / Konsistenz / Wochentag / Bester Tag)
/// fit under the active chart on an iPhone 17 Pro screen without forcing the page
/// into a deep vertical scroll.
///
/// Computation is delegated to `StatsViewModel` so the math stays identical to the
/// old InsightsView — only the presentation changed.
struct BentoInsights: View {
    let entries: [LogEntry]
    let filteredEntries: [LogEntry]
    let stats: [DailyStats]
    let goal: Double
    let viewModel: StatsViewModel

    private var streak: Int { viewModel.streak(entries: entries) }
    private var consistency: Double { viewModel.consistencyScore(stats: stats, goal: goal) }
    private var weekdayAverages: [(String, Double)] { viewModel.weekdayAverages(entries: filteredEntries) }
    private var bestDay: DailyStats? {
        stats.filter { $0.calories > 0 && goal > 0 }
            .min { abs($0.calories - goal) < abs($1.calories - goal) }
    }

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
            spacing: 12
        ) {
            StreakBentoCard(streak: streak)
            ConsistencyBentoCard(consistency: consistency)
            WeekdayBentoCard(averages: weekdayAverages, goal: goal)
            BestDayBentoCard(day: bestDay, goal: goal)
        }
    }
}

// MARK: - Streak

private struct StreakBentoCard: View {
    let streak: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("STREAK")
                .font(.appPill).tracking(0.4)
                .foregroundStyle(Color.seaGlass)

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(streak)")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                Text(streak > 0 ? "🔥" : "💤")
                    .font(.appHeadline)
            }

            Text(streak == 1 ? "Tag in Folge" : "Tage in Folge")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading)
        .padding(14)
        .premiumCard()
    }
}

// MARK: - Konsistenz

private struct ConsistencyBentoCard: View {
    let consistency: Double

    // Konsistenz ring keeps the original InsightsView colour logic so the
    // glance-readability is consistent with the rest of the app.
    private var color: Color {
        consistency >= 70 ? Color.seaGlass
            : consistency >= 40 ? Color.seaGlass.opacity(0.7)
            : Color.warningRed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("KONSISTENZ")
                .font(.appPill).tracking(0.4)
                .foregroundStyle(Color.seaGlass)

            Spacer(minLength: 0)

            HStack {
                ZStack {
                    Circle()
                        .stroke(color.opacity(0.15), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: min(consistency / 100, 1.0))
                        .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.5), value: consistency)
                    Text(String(format: "%.0f%%", consistency))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(color)
                        .contentTransition(.numericText())
                }
                .frame(width: 54, height: 54)

                Spacer(minLength: 0)
            }

            Text("±10% vom Ziel")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading)
        .padding(14)
        .premiumCard()
    }
}

// MARK: - Wochentag mini heatmap

private struct WeekdayBentoCard: View {
    let averages: [(String, Double)]
    let goal: Double

    private var maxAvg: Double { averages.map(\.1).max().flatMap { $0 > 0 ? $0 : nil } ?? 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("WOCHENTAG")
                .font(.appPill).tracking(0.4)
                .foregroundStyle(Color.seaGlass)

            Spacer(minLength: 0)

            HStack(alignment: .bottom, spacing: 4) {
                ForEach(averages, id: \.0) { day, avg in
                    VStack(spacing: 3) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(barColor(avg))
                            .frame(height: avg > 0 ? max(4, CGFloat(avg / maxAvg) * 44) : 3)
                            .frame(maxWidth: .infinity)
                            .animation(.easeInOut(duration: 0.4), value: avg)

                        Text(String(day.prefix(1)))
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 64)
        }
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading)
        .padding(14)
        .premiumCard()
    }

    private func barColor(_ avg: Double) -> Color {
        if avg <= 0 { return Color.themeBorder.opacity(0.4) }
        return goal > 0 && avg > goal ? Color.warningRed : Color.seaGlass
    }
}

// MARK: - Bester Tag

private struct BestDayBentoCard: View {
    let day: DailyStats?
    let goal: Double

    private var deviation: Double {
        guard let day, goal > 0 else { return 0 }
        return (day.calories - goal) / goal * 100
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("BESTER TAG")
                .font(.appPill).tracking(0.4)
                .foregroundStyle(Color.seaGlass)

            Spacer(minLength: 0)

            if let day {
                Text("\(Int(day.calories.rounded()).formatted())")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                    + Text(" kcal")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)

                HStack(spacing: 4) {
                    Text(DateHelper.shortFormatted(day.date))
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                    if goal > 0 {
                        Text(String(format: "%+.0f%%", deviation))
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Color.seaGlass)
                    }
                }
            } else {
                Text("–")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textTertiary)
                Text("Keine Daten")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading)
        .padding(14)
        .premiumCard()
    }
}
