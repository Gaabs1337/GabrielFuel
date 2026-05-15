import SwiftUI
import Charts

struct CalorieChartView: View {
    let stats: [DailyStats]
    let goal: Double
    let viewModel: StatsViewModel

    private var average: Double { viewModel.averageCalories(stats: stats) }
    private var deviation: Double {
        guard goal > 0 else { return 0 }
        return ((average - goal) / goal) * 100
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Kalorien").font(.appHeadline).foregroundStyle(Color.textPrimary)
            HStack {
                Text("\(Int(average)) kcal Ø")
                    .font(.appBody).foregroundStyle(Color.textSecondary)
                Spacer()
                Text(String(format: "Ø %.0f%% %@ Ziel", abs(deviation), deviation < 0 ? "unter" : "über"))
                    .font(.appCaption)
                    .foregroundStyle(abs(deviation) > 10 ? Color.warningRed : Color.textSecondary)
            }

            Chart {
                ForEach(stats, id: \.date) { day in
                    BarMark(
                        x: .value("Tag", day.date, unit: .day),
                        y: .value("kcal", day.calories)
                    )
                    .foregroundStyle(barColor(for: day.calories))
                }
                RuleMark(y: .value("Ziel", goal))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.seaGlass)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Ziel").font(.appCaption).foregroundStyle(Color.seaGlass)
                    }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: stats.count > 14 ? 7 : 1)) {
                AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
            }}
            .frame(height: 180)
        }
        .padding()
        .premiumCard()
    }

    private func barColor(for kcal: Double) -> Color {
        if kcal == 0 { return Color.themeBorder }
        if kcal > goal { return Color.warningRed }
        return Macro.carbs.pair.fg
    }
}
