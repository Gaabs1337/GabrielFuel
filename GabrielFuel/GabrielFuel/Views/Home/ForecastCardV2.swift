import SwiftUI
import SwiftData
import Charts

/// Honest adaptive projection: a corridor backed by visible data coverage,
/// never a single pseudo-precise arrival date.
struct ForecastCardV2: View {
    @Query private var weighings: [WeightEntry]
    @Query private var logs: [LogEntry]
    let settings: UserSettings

    init(settings: UserSettings) {
        self.settings = settings
        // forecastEvidence only inspects the last 14 days of logs; 30-day buffer
        // avoids scanning multi-year history while staying safe across midnight.
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _logs = Query(filter: #Predicate<LogEntry> { $0.date >= cutoff })
    }

    private func computeForecast(trendPoints: [TrendWeightCalculator.TrendPoint]) -> AdaptiveAlgorithmService.Forecast {
        let trendToday = trendPoints.last?.trend
        let trend14dAgo = TrendWeightCalculator.trendValue(daysAgo: 14, in: trendPoints)

        guard let trendToday = trendToday,
              let goalRate = settings.weeklyRateKg else {
            return .historyTooShort
        }
        return AdaptiveAlgorithmService.computeForecast(
            trendToday: trendToday,
            trend14dAgo: trend14dAgo,
            targetWeight: settings.targetWeightKg,
            goalRateKgPerWeek: goalRate,
            latestMeasuredWeight: weighings.max(by: { $0.date < $1.date })?.weight,
            evidence: AdaptiveAlgorithmService.forecastEvidence(
                weighings: weighings,
                logs: logs,
                trendPoints: trendPoints
            ),
            measuredRateKgPerWeek: TrendWeightCalculator.robustRate(weighings: weighings, endingAt: Date())?.kgPerWeek
        )
    }

    var body: some View {
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let forecast = computeForecast(trendPoints: trendPoints)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text("Prognose")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                Spacer()
                if case .etaRange(let window) = forecast {
                    confidenceBadge(window.confidence)
                }
            }

            content(forecast: forecast, trendPoints: trendPoints)
        }
        .padding(16)
        .premiumCard()
    }

    @ViewBuilder
    private func content(
        forecast: AdaptiveAlgorithmService.Forecast,
        trendPoints: [TrendWeightCalculator.TrendPoint]
    ) -> some View {
        switch forecast {
        case .historyTooShort:
            quietState(message: "Prognose verfügbar nach 14 Tagen Trend-Daten.")
        case .targetReached:
            reachedState
        case .trendStable:
            quietState(message: "Trend stabil — Empfehlung steht aus.")
        case .trendOpposed:
            warningState(message: "Trend gegenläufig — Anpassung beim nächsten Check-in.")
        case .rateOnly(let kgPerWeek):
            rateOnlyState(kgPerWeek: kgPerWeek, trendPoints: trendPoints)
        case .etaRange(let window):
            etaState(window: window, trendPoints: trendPoints)
        }
    }

    private var reachedState: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.appTitle)
                .foregroundStyle(Color.seaGlass)
            VStack(alignment: .leading, spacing: 2) {
                Text("Zielgewicht erreicht")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                if let target = settings.targetWeightKg {
                    Text("Dein Trend hat das Ziel von \(formatWeight(target)) erreicht.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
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

    private func rateOnlyState(kgPerWeek: Double, trendPoints: [TrendWeightCalculator.TrendPoint]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formatRate(kgPerWeek))
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                Text("/ Woche")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            }
            sparkline(trendPoints: trendPoints)
        }
    }

    private func etaState(window: ForecastWindow, trendPoints: [TrendWeightCalculator.TrendPoint]) -> some View {
        let earliest = max(1, Int(floor(window.earliestWeeks)))
        let latest = max(earliest, Int(ceil(window.latestWeeks)))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(earliest)–\(latest)")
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
            sparkline(trendPoints: trendPoints)

            HStack(spacing: 0) {
                evidenceMetric("Wiegungen", "\(window.evidence.weighInDays14)/14")
                evidenceDivider
                evidenceMetric("Log-Tage", "\(window.evidence.logDays14)/14")
                evidenceDivider
                evidenceMetric("Trend", "\(window.evidence.trendHistoryDays) T")
            }

            Text("Bei deiner aktuellen Rate von \(formatRate(window.kgPerWeek))/Woche liegt das realistische Fenster zwischen \(etaDateString(weeks: window.earliestWeeks)) und \(etaDateString(weeks: window.latestWeeks)).")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func confidenceBadge(_ confidence: ForecastConfidence) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.seaGlass.opacity(confidence == .low ? 0.42 : 1))
                .frame(width: 5, height: 5)
            Text(confidence.displayName)
                .font(.appPill)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.seaGlass.opacity(0.10)))
        .accessibilityLabel("Datenqualität: \(confidence.displayName)")
    }

    private func evidenceMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.appNumericSm)
                .foregroundStyle(Color.textPrimary)
                .monospacedDigit()
            Text(label)
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var evidenceDivider: some View {
        Rectangle()
            .fill(Color.themeBorder)
            .frame(width: 0.5, height: 28)
            .padding(.horizontal, 10)
    }

    @ViewBuilder
    private func sparkline(trendPoints: [TrendWeightCalculator.TrendPoint]) -> some View {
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
        String(german: "%.1f kg", kg)
    }

    private func formatRate(_ kg: Double) -> String {
        let sign = kg >= 0 ? "+" : ""
        return "\(sign)\(String(german: "%.2f", kg)) kg"
    }

    // Audit fix I-5: cache the ETA formatter so we don't rebuild it on every render
    // of the forecast card.
    private static let etaFormatter: DateFormatter = {
        let f = DateFormatter()
        // A low-confidence corridor can cross New Year. Omitting the year made
        // "Dezember bis Juli" look as if the upper bound were in the past.
        f.dateFormat = "d. MMM yyyy"
        f.locale = Locale(identifier: "de_DE")
        return f
    }()

    private func etaDateString(weeks: Double) -> String {
        let date = Date().addingTimeInterval(weeks * 7 * 86_400)
        return Self.etaFormatter.string(from: date)
    }
}
