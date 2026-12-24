import SwiftUI
import Charts

struct CalorieChartView: View {
    let stats: [DailyStats]
    let goal: Double
    let viewModel: StatsViewModel
    @Environment(\.openStatsDay) private var openStatsDay

    private var average: Double { viewModel.averageCalories(stats: stats) }
    private var deviation: Double {
        guard goal > 0 else { return 0 }
        return ((average - goal) / goal) * 100
    }

    /// Daily bars become unreadable slivers past ~30 days (90-day view = ~3.8pt per
    /// bar at full width), which is the "verbuggt" rendering the user reported.
    /// Switch to weekly averages once the range is long enough that bar density
    /// would otherwise overwhelm the chart.
    private var useWeeklyBuckets: Bool { stats.count > 30 }

    private var displayBars: [CalorieBar] {
        useWeeklyBuckets ? CalorieBar.weeklyBuckets(from: stats) : stats.map { CalorieBar(date: $0.date, calories: $0.calories) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Kalorien").font(.appHeadline).foregroundStyle(Color.textPrimary)
            HStack {
                Text("\(Energy.text(average)) Ø")
                    .font(.appBody).foregroundStyle(Color.textSecondary)
                Spacer()
                Text(String(german: "Ø %.0f%% %@ Ziel", abs(deviation), deviation < 0 ? "unter" : "über"))
                    .font(.appCaption)
                    .foregroundStyle(abs(deviation) > 10 ? Color.warningRed : Color.textSecondary)
            }
            if useWeeklyBuckets {
                Text("Wochen-Ø")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }

            Chart {
                ForEach(displayBars, id: \.date) { bar in
                    BarMark(
                        x: .value(useWeeklyBuckets ? "Woche" : "Tag", bar.date, unit: useWeeklyBuckets ? .weekOfYear : .day),
                        y: .value(Energy.unit, Energy.value(bar.calories))
                    )
                    .foregroundStyle(barColor(for: bar.calories))
                }
                RuleMark(y: .value("Ziel", Energy.value(goal)))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.seaGlass)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Ziel").font(.appCaption).foregroundStyle(Color.seaGlass)
                    }
            }
            .chartXAxis {
                if useWeeklyBuckets {
                    AxisMarks(values: .stride(by: .weekOfYear, count: max(1, displayBars.count / 6))) {
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
                    }
                } else {
                    AxisMarks(values: .stride(by: .day, count: stats.count > 14 ? 7 : 1)) {
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
                    }
                }
            }
            .chartOverlay { proxy in
                // Daily bars open that day; weekly buckets stay a summary.
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { location in
                            guard !useWeeklyBuckets, let plot = proxy.plotFrame else { return }
                            let x = location.x - geo[plot].origin.x
                            guard let date: Date = proxy.value(atX: x), date <= Date() else { return }
                            openStatsDay?(date)
                        }
                }
            }
            .frame(height: 180)
            if !useWeeklyBuckets {
                Text("Tippe auf einen Balken für den Tag")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
        }
        .padding()
        .premiumCard()
    }

    private func barColor(for kcal: Double) -> Color {
        if kcal == 0 { return Color.themeBorder }
        if kcal > goal { return Color.warningRed }
        return StatsTint.kalorien.base
    }
}

/// Render-layer bar — abstracts over daily and weekly aggregations so the chart body
/// stays single-pass.
private struct CalorieBar {
    let date: Date
    let calories: Double

    /// Groups daily stats into ISO weeks (Mon-first) and averages logged days within
    /// each week. Days with zero calories are excluded from the denominator so a single
    /// empty day in an otherwise full week doesn't artificially deflate the bar.
    static func weeklyBuckets(from stats: [DailyStats]) -> [CalorieBar] {
        var cal = Calendar(identifier: .iso8601)
        cal.firstWeekday = 2  // Monday
        var buckets: [(weekStart: Date, total: Double, count: Int)] = []
        for day in stats {
            guard let weekStart = cal.dateInterval(of: .weekOfYear, for: day.date)?.start else { continue }
            if let last = buckets.last, last.weekStart == weekStart {
                buckets[buckets.count - 1].total += day.calories
                if day.calories > 0 { buckets[buckets.count - 1].count += 1 }
            } else {
                buckets.append((weekStart, day.calories, day.calories > 0 ? 1 : 0))
            }
        }
        return buckets.map {
            CalorieBar(
                date: $0.weekStart,
                calories: $0.count > 0 ? $0.total / Double($0.count) : 0
            )
        }
    }
}
