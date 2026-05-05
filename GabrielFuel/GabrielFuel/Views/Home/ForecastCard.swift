import SwiftUI
import SwiftData

/// Passive forecast display below the calorie ring on Home. Updates whenever a new
/// weighing arrives — no user action required. Hidden when adaptive mode is disabled.
struct ForecastCard: View {
    @Query private var weighings: [WeightEntry]
    let settings: UserSettings

    private var forecast: AdaptiveAlgorithmService.Forecast {
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(.blue)
                Text("Forecast").font(.headline)
            }
            content
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var content: some View {
        switch forecast {
        case .historyTooShort:
            Text("Forecast verfügbar nach 14 Tagen Trend-Daten.")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        case .trendStable:
            Text("Trend stabil — Empfehlung steht aus.")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        case .trendOpposed:
            Text("Trend gegenläufig — Anpassung beim nächsten Check-in.")
                .foregroundStyle(.orange)
                .font(.subheadline)
        case .rateOnly(let kgPerWeek):
            Text(String(format: "Trend: %.2f kg/Woche", kgPerWeek))
                .font(.subheadline)
        case .eta(let weeks, let kgPerWeek):
            VStack(alignment: .leading, spacing: 4) {
                if let target = settings.targetWeightKg {
                    Text(String(format: "Bei aktuellem Trend: %.0f kg in ≈ %.1f Wochen", target, weeks))
                        .font(.subheadline)
                }
                Text(String(format: "Trend: %.2f kg/Woche · ETA: %@", kgPerWeek, etaDateString(weeks: weeks)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func etaDateString(weeks: Double) -> String {
        let date = Date().addingTimeInterval(weeks * 7 * 86_400)
        let formatter = DateFormatter()
        formatter.dateFormat = "d. MMM"
        formatter.locale = Locale(identifier: "de_DE")
        return formatter.string(from: date)
    }
}
