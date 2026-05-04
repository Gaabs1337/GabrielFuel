import SwiftUI
import Charts

struct MacroTrendView: View {
    let stats: [DailyStats]
    let proteinGoal: Double?
    let carbsGoal: Double?
    let fatGoal: Double?
    let viewModel: StatsViewModel

    @State private var selectedDate: Date?

    private var proteinMA: [Double] { viewModel.movingAverage(values: stats.map(\.protein)) }
    private var carbsMA: [Double] { viewModel.movingAverage(values: stats.map(\.carbs)) }
    private var fatMA: [Double] { viewModel.movingAverage(values: stats.map(\.fat)) }

    private var selectedStats: DailyStats? {
        guard let d = selectedDate else { return nil }
        return stats.first { Calendar.current.isDate($0.date, inSameDayAs: d) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Makro-Trends").font(.headline)
            HStack(spacing: 12) {
                macroLegend("Protein", color: Color(hex: "#4A90D9"))
                macroLegend("Kohlenhydrate", color: Color(hex: "#F5A623"))
                macroLegend("Fett", color: Color(hex: "#D0021B"))
            }

            if let sel = selectedStats {
                HStack(spacing: 16) {
                    Text(DateHelper.shortFormatted(sel.date))
                        .font(.caption).foregroundStyle(.secondary)
                    Text("P: \(Int(sel.protein))g")
                        .font(.caption).foregroundStyle(Color(hex: "#4A90D9"))
                    Text("KH: \(Int(sel.carbs))g")
                        .font(.caption).foregroundStyle(Color(hex: "#F5A623"))
                    Text("F: \(Int(sel.fat))g")
                        .font(.caption).foregroundStyle(Color(hex: "#D0021B"))
                    Spacer()
                    Button { selectedDate = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .background(Color(.tertiarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Chart {
                ForEach(Array(stats.enumerated()), id: \.offset) { i, day in
                    LineMark(
                        x: .value("Tag", day.date, unit: .day),
                        y: .value("g", proteinMA[i]),
                        series: .value("Serie", "Protein")
                    )
                    .foregroundStyle(Color(hex: "#4A90D9"))

                    LineMark(
                        x: .value("Tag", day.date, unit: .day),
                        y: .value("g", carbsMA[i]),
                        series: .value("Serie", "Kohlenhydrate")
                    )
                    .foregroundStyle(Color(hex: "#F5A623"))

                    LineMark(
                        x: .value("Tag", day.date, unit: .day),
                        y: .value("g", fatMA[i]),
                        series: .value("Serie", "Fett")
                    )
                    .foregroundStyle(Color(hex: "#D0021B"))
                }
                if let pg = proteinGoal {
                    RuleMark(y: .value("Protein-Ziel", pg))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        .foregroundStyle(Color(hex: "#4A90D9").opacity(0.5))
                }
                if let cg = carbsGoal {
                    RuleMark(y: .value("Carbs-Ziel", cg))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        .foregroundStyle(Color(hex: "#F5A623").opacity(0.5))
                }
                if let fg = fatGoal {
                    RuleMark(y: .value("Fett-Ziel", fg))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        .foregroundStyle(Color(hex: "#D0021B").opacity(0.5))
                }
                if let d = selectedDate {
                    RuleMark(x: .value("Tag", d, unit: .day))
                        .foregroundStyle(.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartYAxisLabel("Gramm")
            .frame(height: 200)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func macroLegend(_ label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
