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

    /// Roughly four to seven labels per range; months once days get too dense.
    private var xAxis: some AxisContent {
        let days = stats.count
        let monthly = days > 30
        return YearAwareAxis(
            from: stats.first?.date ?? Date(),
            to: stats.last?.date ?? Date(),
            stride: monthly ? .month : .day,
            count: monthly ? (days > 180 ? 2 : 1) : (days > 14 ? 7 : 1)
        ).marks(
            format: monthly ? .dateTime.month(.abbreviated) : .dateTime.day().month(.abbreviated),
            centered: monthly ? nil : true,
            gridLines: true
        )
    }

    private var selectedStats: DailyStats? {
        guard let d = selectedDate else { return nil }
        return stats.first { Calendar.current.isDate($0.date, inSameDayAs: d) }
    }

    var body: some View {
        let hasMacroData = stats.contains { $0.protein > 0 || $0.carbs > 0 || $0.fat > 0 }
        let pMA = hasMacroData ? proteinMA : []
        let cMA = hasMacroData ? carbsMA : []
        let fMA = hasMacroData ? fatMA : []

        return VStack(alignment: .leading, spacing: 8) {
            Text("Makro-Trends").font(.appHeadline).foregroundStyle(Color.textPrimary)
            HStack(spacing: 12) {
                macroLegend(Macro.protein.label, color: Macro.protein.pair.bg)
                macroLegend(Macro.carbs.label, color: Macro.carbs.pair.bg)
                macroLegend(Macro.fat.label, color: Macro.fat.pair.bg)
            }

            if !hasMacroData {
                Text("Noch keine Makros in diesem Zeitraum geloggt.")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                if let sel = selectedStats {
                    HStack(spacing: 16) {
                        Text(DateHelper.shortDay(sel.date))
                            .font(.appCaption).foregroundStyle(Color.textSecondary)
                        Text("P: \(Int(sel.protein))g")
                            .font(.appCaption).foregroundStyle(Macro.protein.pair.fg)
                        Text("KH: \(Int(sel.carbs))g")
                            .font(.appCaption).foregroundStyle(Macro.carbs.pair.fg)
                        Text("F: \(Int(sel.fat))g")
                            .font(.appCaption).foregroundStyle(Macro.fat.pair.fg)
                        Spacer()
                        Button { selectedDate = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary)
                        }
                    }
                    .padding(8)
                    .background(Color.bgTertiary)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Chart {
                    ForEach(Array(stats.enumerated()), id: \.offset) { i, day in
                        LineMark(
                            x: .value("Tag", day.date, unit: .day),
                            y: .value("g", pMA[i]),
                            series: .value("Serie", "Protein")
                        )
                        .foregroundStyle(Macro.protein.pair.bg)

                        LineMark(
                            x: .value("Tag", day.date, unit: .day),
                            y: .value("g", cMA[i]),
                            series: .value("Serie", "Kohlenhydrate")
                        )
                        .foregroundStyle(Macro.carbs.pair.bg)

                        LineMark(
                            x: .value("Tag", day.date, unit: .day),
                            y: .value("g", fMA[i]),
                            series: .value("Serie", "Fett")
                        )
                        .foregroundStyle(Macro.fat.pair.bg)
                    }
                    if let pg = proteinGoal {
                        RuleMark(y: .value("Protein-Ziel", pg))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                            .foregroundStyle(Macro.protein.pair.bg.opacity(0.5))
                    }
                    if let cg = carbsGoal {
                        RuleMark(y: .value("Carbs-Ziel", cg))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                            .foregroundStyle(Macro.carbs.pair.bg.opacity(0.5))
                    }
                    if let fg = fatGoal {
                        RuleMark(y: .value("Fett-Ziel", fg))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                            .foregroundStyle(Macro.fat.pair.bg.opacity(0.5))
                    }
                    if let d = selectedDate {
                        RuleMark(x: .value("Tag", d, unit: .day))
                            .foregroundStyle(Color.textSecondary.opacity(0.4))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartXAxis { xAxis }
                .chartXSelection(value: $selectedDate)
                .chartYAxisLabel("Gramm")
                .frame(height: 200)
            }
        }
        .padding()
        .premiumCard()
    }

    private func macroLegend(_ label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.appCaption).foregroundStyle(Color.textSecondary)
        }
    }
}
