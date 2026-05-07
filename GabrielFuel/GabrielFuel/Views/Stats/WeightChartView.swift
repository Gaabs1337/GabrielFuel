import SwiftUI
import SwiftData
import Charts

struct WeightChartView: View {
    let entries: [WeightEntry]       // chart range (filtered by date picker)
    let onAddWeight: () -> Void      // opens modal for a specific date

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var allWeightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]

    private var sorted: [WeightEntry] { entries.sorted { $0.date < $1.date } }

    private var todayEntry: WeightEntry? {
        allWeightEntries.first { Calendar.current.isDateInToday($0.date) }
    }

    private var delta: Double? {
        guard let first = sorted.first, let last = sorted.last,
              first.id != last.id else { return nil }
        return last.weight - first.weight
    }

    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header row
            HStack(alignment: .center) {
                Text("Gewicht").font(.headline)
                Spacer()
                if let d = delta {
                    deltaPill(d)
                }
                Button(action: onAddWeight) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(.orange)
                        .font(.title3)
                }
                .padding(.leading, 8)
            }
            .padding(.bottom, 14)

            // Inline weight stepper (today's entry)
            if let entry = todayEntry {
                weightStepper(entry: entry)
                    .padding(.bottom, 16)
            } else {
                noEntryToday
                    .padding(.bottom, 16)
            }

            // Chart
            if entries.isEmpty {
                Text("Noch keine Gewichtseinträge")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                weightChart
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Subviews

    @ViewBuilder
    private func weightStepper(entry: WeightEntry) -> some View {
        HStack(spacing: 0) {
            // Minus
            stepperButton(systemName: "minus", color: Color(hex: "#4A90D9")) {
                adjustWeight(entry: entry, delta: -0.1)
            }

            Spacer()

            // Weight display
            VStack(spacing: 3) {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(String(format: "%.1f", entry.weight))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.15), value: entry.weight)
                    Text("kg")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                }
                Label("heute", systemImage: "clock")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .labelStyle(.titleAndIcon)
            }

            Spacer()

            // Plus
            stepperButton(systemName: "plus", color: Color(hex: "#FF9A00")) {
                adjustWeight(entry: entry, delta: +0.1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var noEntryToday: some View {
        HStack {
            Image(systemName: "scalemass")
                .foregroundStyle(.secondary)
                .font(.title3)
            Text("Kein Eintrag für heute")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Button(action: onAddWeight) {
                Text("Eintragen")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.12))
                    .clipShape(Capsule())
            }
        }
        .padding(12)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var weightChart: some View {
        Chart {
            ForEach(sorted, id: \.id) { entry in
                LineMark(
                    x: .value("Datum", entry.date, unit: .day),
                    y: .value("kg", entry.weight),
                    series: .value("Serie", "Gewicht")
                )
                .foregroundStyle(Color(hex: "#FF9A00"))
                .interpolationMethod(.catmullRom)

                AreaMark(
                    x: .value("Datum", entry.date, unit: .day),
                    y: .value("kg", entry.weight)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color(hex: "#FF9A00").opacity(0.2), .clear],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)

                PointMark(
                    x: .value("Datum", entry.date, unit: .day),
                    y: .value("kg", entry.weight)
                )
                .foregroundStyle(Color(hex: "#FF9A00"))
                .symbolSize(30)
            }

            // Trend line
            ForEach(trendLine, id: \.date) { point in
                LineMark(
                    x: .value("Datum", point.date, unit: .day),
                    y: .value("kg", point.weight),
                    series: .value("Serie", "Trend")
                )
                .foregroundStyle(Color.primary.opacity(0.2))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5]))
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: sorted.count > 14 ? 7 : 1)) {
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartYAxisLabel("kg", position: .trailing)
        .frame(height: 160)
    }

    // MARK: - Helpers

    private func stepperButton(systemName: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 50, height: 50)
                .background(color.opacity(0.12))
                .clipShape(Circle())
        }
    }

    private func deltaPill(_ d: Double) -> some View {
        let isLoss = d < 0
        let color: Color = isLoss ? Color(hex: "#2CC59A") : Color(hex: "#FF4444")
        return Text(String(format: "%+.1f kg", d))
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }

    /// Trend points to overlay on the weight chart. When adaptive mode is on, uses the
    /// algorithm's EWMA-smoothed trend (matches what the check-in math uses). Otherwise
    /// falls back to the simple linear regression that existed before Phase 2.
    private var trendLine: [(date: Date, weight: Double)] {
        let adaptive = settings.first?.adaptiveModeEnabled ?? false
        if adaptive {
            // EWMA trend, restricted to the chart's filtered date range.
            let allTrend = TrendWeightCalculator.computeTrend(weighings: allWeightEntries)
            guard let firstDate = sorted.first?.date,
                  let lastDate = sorted.last?.date else { return [] }
            return allTrend
                .filter { $0.date >= firstDate && $0.date <= lastDate }
                .map { (date: $0.date, weight: $0.trend) }
        } else {
            // Original linear regression.
            guard sorted.count >= 2 else { return [] }
            let xs = sorted.enumerated().map { Double($0.offset) }
            let ys = sorted.map { $0.weight }
            let n = Double(xs.count)
            let sumX = xs.reduce(0, +), sumY = ys.reduce(0, +)
            let sumXY = zip(xs, ys).reduce(0.0) { $0 + $1.0 * $1.1 }
            let sumX2 = xs.reduce(0.0) { $0 + $1 * $1 }
            let denom = n * sumX2 - sumX * sumX
            guard denom != 0 else { return [] }
            let slope = (n * sumXY - sumX * sumY) / denom
            let intercept = (sumY - slope * sumX) / n
            return sorted.enumerated().map { i, e in
                (date: e.date, weight: slope * Double(i) + intercept)
            }
        }
    }

    // MARK: - Weight Adjustment

    private func adjustWeight(entry: WeightEntry, delta: Double) {
        let raw = entry.weight * 10 + delta * 10
        let rounded = raw.rounded()
        let newWeight = max(1.0, rounded / 10)
        entry.weight = newWeight
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if syncEnabled {
            let entryId = entry.id
            let entryDate = entry.date
            Task { try? await healthKitService.writeWeight(newWeight, date: entryDate, externalId: entryId) }
        }
    }
}
