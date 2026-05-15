import SwiftUI
import Charts

struct InsightsView: View {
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
    private var worstDay: DailyStats? {
        stats.filter { $0.calories > 0 }
            .max { abs($0.calories - goal) < abs($1.calories - goal) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Insights").font(.appHeadline).foregroundStyle(Color.textPrimary)
                Spacer()
            }

            // Streak + Konsistenz
            HStack(spacing: 12) {
                StreakCard(streak: streak)
                ConsistencyCard(consistency: consistency)
            }
            .frame(height: 120)

            // Bester / Schlechtester Tag
            if bestDay != nil || worstDay != nil {
                HStack(spacing: 12) {
                    if let best = bestDay {
                        DayHighlightCard(
                            title: "Bester Tag",
                            date: best.date,
                            calories: best.calories,
                            goal: goal,
                            isGood: true
                        )
                    }
                    if let worst = worstDay {
                        DayHighlightCard(
                            title: "Abweichung",
                            date: worst.date,
                            calories: worst.calories,
                            goal: goal,
                            isGood: false
                        )
                    }
                }
            }

            // Wochentag-Muster
            if !weekdayAverages.isEmpty {
                WeekdayHeatmapCard(averages: weekdayAverages, goal: goal)
            }
        }
        .padding()
        .premiumCard()
    }
}

// MARK: - Streak Card

struct StreakCard: View {
    let streak: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(streak > 0 ? "🔥" : "💤")
                .font(.appTitle)

            Spacer()

            Text("\(streak)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)

            Text(streak == 1 ? "Tag Streak" : "Tage Streak")
                .font(.appCaption)
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            streak > 0
                ? LinearGradient(
                    colors: [Color.seaGlass, Color.seaGlass.opacity(0.7)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                  )
                : LinearGradient(
                    colors: [Color.themeBorder.opacity(0.6), Color.themeBorder.opacity(0.4)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                  )
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Konsistenz Card

struct ConsistencyCard: View {
    let consistency: Double

    // Konsistenz ring uses brand teal as a neutral stats indicator (not a
    // HealthKit surface, so seaGlass is the right token here). Saturation
    // varies with score so glance-readability tracks behaviour.
    private var color: Color {
        consistency >= 70 ? Color.seaGlass
            : consistency >= 40 ? Color.seaGlass.opacity(0.7)
            : Color.warningRed
    }

    var body: some View {
        VStack(spacing: 6) {
            Text("Konsistenz")
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            ZStack {
                Circle()
                    .stroke(color.opacity(0.15), lineWidth: 9)
                Circle()
                    .trim(from: 0, to: min(consistency / 100, 1.0))
                    .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.5), value: consistency)
                    .shadow(color: color.opacity(0.3), radius: 4)

                Text(String(format: "%.0f%%", consistency))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
            }
            .frame(width: 64, height: 64)

            Spacer()

            Text("±10% vom Ziel")
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.bgTertiary)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Day Highlight Card

struct DayHighlightCard: View {
    let title: String
    let date: Date
    let calories: Double
    let goal: Double
    let isGood: Bool

    private var color: Color { isGood ? Color.seaGlass : Color.warningRed }
    private var icon: String { isGood ? "star.fill" : "exclamationmark.triangle.fill" }
    private var deviation: Double { goal > 0 ? (calories - goal) / goal * 100 : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(color)
                Spacer()
            }

            Text(DateHelper.shortFormatted(date))
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)

            Spacer()

            Text("\(Int(calories)) kcal")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.textPrimary)

            if goal > 0 {
                Text(String(format: "%+.0f%%", deviation))
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(color.opacity(0.9))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(color.opacity(0.18), lineWidth: 1)
        )
    }
}

// MARK: - Weekday Heatmap

struct WeekdayHeatmapCard: View {
    let averages: [(String, Double)]
    let goal: Double

    private var maxAvg: Double { averages.map(\.1).max().flatMap { $0 > 0 ? $0 : nil } ?? 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wochentag-Muster")
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(averages, id: \.0) { day, avg in
                    VStack(spacing: 5) {
                        if avg > 0 {
                            Text("\(Int(avg / 1000 >= 1 ? avg / 1000 : avg))\(avg / 1000 >= 1 ? "k" : "")")
                                .font(.appCaption)
                                .foregroundStyle(Color.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 5)
                            .fill(barGradient(avg))
                            .frame(height: avg > 0 ? max(6, CGFloat(avg / maxAvg) * 64) : 4)
                            .frame(maxWidth: .infinity)
                            .animation(.easeInOut(duration: 0.4), value: avg)

                        Text(day)
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 90)
        }
        .padding(14)
        .background(Color.bgTertiary)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func barGradient(_ avg: Double) -> LinearGradient {
        let color: Color = goal > 0 && avg > goal
            ? Color.warningRed
            : Color.seaGlass
        return LinearGradient(
            colors: [color, color.opacity(0.6)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
