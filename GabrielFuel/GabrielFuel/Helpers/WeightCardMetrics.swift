import Foundation

/// Pure presentation-logic helpers for the Home GEWICHT card.
/// Kept separate from the SwiftUI view so the goal-progress and sparkline
/// windowing math can be unit-tested without a view context.
enum WeightCardMetrics {

    // MARK: Goal progress

    struct GoalProgress: Equatable {
        /// 0...1 fraction of the way from the starting weight to the target.
        let fraction: Double
        /// Signed remaining distance to target (target − current). Negative = above target.
        let remainingKg: Double
    }

    /// Progress from `startKg` toward `targetKg`. Direction-agnostic: works for
    /// cuts (target < start) and bulks (target > start). Returns nil when the
    /// start/target span is too small to show meaningful progress.
    static func goalProgress(startKg: Double, currentKg: Double, targetKg: Double) -> GoalProgress? {
        let span = targetKg - startKg
        guard abs(span) >= 0.1 else { return nil }
        let raw = (currentKg - startKg) / span
        let clamped = min(max(raw, 0.0), 1.0)
        return GoalProgress(fraction: clamped, remainingKg: targetKg - currentKg)
    }

    // MARK: Sparkline

    struct DatedValue: Equatable {
        let date: Date
        let value: Double
    }

    struct SparklineData: Equatable {
        /// Actual weigh-ins within the window, chronological.
        let rawPoints: [DatedValue]
        /// EWMA trend within the window (empty when <5 lifetime weighings).
        let trendPoints: [DatedValue]
        /// Whether there is enough data to render a meaningful sparkline.
        var isVisible: Bool { rawPoints.count >= 2 }
    }

    /// Builds sparkline data for the last `days` days relative to `now`.
    /// Trend reuses the Stats EWMA (`TrendWeightCalculator`), filtered to the window.
    static func sparkline(entries: [WeightEntry], now: Date = Date(), days: Int = 30) -> SparklineData {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: now)) ?? now
        let sorted = entries.sorted { $0.date < $1.date }
        let raw = sorted
            .filter { $0.date >= cutoff }
            .map { DatedValue(date: $0.date, value: $0.weight) }
        let trend = TrendWeightCalculator.computeTrend(weighings: entries)
            .filter { $0.date >= cutoff }
            .map { DatedValue(date: $0.date, value: $0.trend) }
        return SparklineData(rawPoints: raw, trendPoints: trend)
    }
}
