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
            Text("Kalorien").font(.headline)
            HStack {
                Text("\(Int(average)) kcal Ø")
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "Ø %.0f%% %@ Ziel", abs(deviation), deviation < 0 ? "unter" : "über"))
                    .font(.caption)
                    .foregroundStyle(abs(deviation) > 10 ? .orange : .secondary)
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
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Ziel").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: stats.count > 14 ? 7 : 1)) {
                AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
            }}
            .frame(height: 180)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func barColor(for kcal: Double) -> Color {
        if kcal == 0 { return .gray.opacity(0.3) }
        if kcal > goal { return .red }
        if kcal > goal * 0.9 { return .orange }
        return .orange.opacity(0.7)
    }
}
