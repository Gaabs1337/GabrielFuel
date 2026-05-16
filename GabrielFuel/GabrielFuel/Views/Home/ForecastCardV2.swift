import SwiftUI
import SwiftData
import Charts

/// Hero forecast card on Home — displays the adaptive-mode prognosis.
/// Hidden when adaptive mode is disabled.
///
/// V2 visual layer: premium card chrome + seaGlass overline, hero ETA stat,
/// sparkline trend line (with optional dashed target rule), caption with rate
/// and ETA date. All algorithm logic is preserved verbatim from V1 — only
/// the rendering changed.
struct ForecastCardV2: View {
    @Query private var weighings: [WeightEntry]
    let settings: UserSettings

    private var forecast: AdaptiveAlgorithmService.Forecast {
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date()) ?? Date()
        let trend14dAgo = trendPoints.last(where: { $0.date <= cutoff14d })?.trend

        guard let trendToday = trendToday,
              let goalRate = settings.weeklyRateKg else {
            return .historyTooShort
        }
        return AdaptiveAlgorithmService.computeForecast(
            trendToday: trendToday,
            trend14dAgo: trend14dAgo,
            targetWeight: settings.targetWeightKg,
            goalRateKgPerWeek: goalRate
        )
    }

    private var trendPoints: [TrendWeightCalculator.TrendPoint] {
        TrendWeightCalculator.computeTrend(weighings: weighings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PROGNOSE")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Spacer()
            }

            content
        }
        .padding(16)
        .premiumCard()
    }

    @ViewBuilder
    private var content: some View {
        switch forecast {
        case .historyTooShort:
            quietState(message: "Prognose verfügbar nach 14 Tagen Trend-Daten.")
        case .trendStable:
            quietState(message: "Trend stabil — Empfehlung steht aus.")
        case .trendOpposed:
            warningState(message: "Trend gegenläufig — Anpassung beim nächsten Check-in.")
        case .rateOnly(let kgPerWeek):
            rateOnlyState(kgPerWeek: kgPerWeek)
        case .eta(let weeks, let kgPerWeek):
            etaState(weeks: weeks, kgPerWeek: kgPerWeek)
        }
    }

    private func quietState(message: String) -> some View {
        Text(message)
            .font(.appBody)
            .foregroundStyle(Color.textSecondary)
    }

    private func warningState(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.warningRed)
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private func rateOnlyState(kgPerWeek: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formatRate(kgPerWeek))
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                Text("/ Woche")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            }
            sparkline
        }
    }

    private func etaState(weeks: Double, kgPerWeek: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(weeks.rounded()))")
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                if let target = settings.targetWeightKg {
                    Text("Wochen bis \(formatWeight(target))")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                } else {
                    Text("Wochen")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            sparkline
            Text("Aktuelle Rate: \(formatRate(kgPerWeek)) · ETA: \(etaDateString(weeks: weeks))")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
        }
    }

    @ViewBuilder
    private var sparkline: some View {
        if trendPoints.count >= 2 {
            Chart {
                ForEach(trendPoints, id: \.date) { p in
                    LineMark(
                        x: .value("Tag", p.date),
                        y: .value("kg", p.trend)
                    )
                    .foregroundStyle(Color.seaGlass)
                    .interpolationMethod(.catmullRom)
                }
                if let target = settings.targetWeightKg {
                    RuleMark(y: .value("Ziel", target))
                        .foregroundStyle(Color.textTertiary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
            .frame(height: 56)
        }
    }

    private func formatWeight(_ kg: Double) -> String {
        String(format: "%.1f kg", kg)
    }

    private func formatRate(_ kg: Double) -> String {
        let sign = kg >= 0 ? "+" : ""
        return "\(sign)\(String(format: "%.2f", kg)) kg"
    }

    // Audit fix I-5: cache the ETA formatter so we don't rebuild it on every render
    // of the forecast card.
    private static let etaFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d. MMM"
        f.locale = Locale(identifier: "de_DE")
        return f
    }()

    private func etaDateString(weeks: Double) -> String {
        let date = Date().addingTimeInterval(weeks * 7 * 86_400)
        return Self.etaFormatter.string(from: date)
    }
}
