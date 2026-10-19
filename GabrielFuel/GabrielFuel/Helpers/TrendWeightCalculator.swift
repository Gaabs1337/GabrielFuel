import Foundation

/// Pure EWMA-based trend weight calculator. Returns an array of (date, trend) points
/// in chronological order. Empty if fewer than 5 lifetime weighings.
///
/// Formula:
///   bootstrap_trend = mean(first_5_weighings)
///   For each subsequent weighing:
///     days_gap = current.date - previous.date (in days)
///     α_eff = 1 − 0.9^days_gap
///     new_trend = α_eff × current.weight + (1 − α_eff) × prev_trend
///
/// Days without a weighing produce no new trend point — trend updates only on
/// new measurements (Hacker's Diet convention).
enum TrendWeightCalculator {
    private static let baseAlpha = 0.1

    struct TrendPoint: Equatable {
        let date: Date
        let trend: Double
    }

    static func computeTrend(weighings: [WeightEntry]) -> [TrendPoint] {
        guard weighings.count >= 5 else { return [] }
        let sorted = weighings.sorted { $0.date < $1.date }

        // Bootstrap: mean of first 5, anchored at the date of the 5th entry.
        let bootstrap = sorted.prefix(5)
        let initialTrend = bootstrap.reduce(0.0) { $0 + $1.weight } / Double(bootstrap.count)
        let initialDate = bootstrap.last!.date

        var points: [TrendPoint] = [TrendPoint(date: initialDate, trend: initialTrend)]

        // Apply EWMA to each subsequent weighing.
        for weighing in sorted.dropFirst(5) {
            let prev = points.last!
            let daysGap = max(1, daysBetween(prev.date, weighing.date))
            let alpha = 1.0 - pow(1.0 - baseAlpha, Double(daysGap))
            let newTrend = alpha * weighing.weight + (1.0 - alpha) * prev.trend
            points.append(TrendPoint(date: weighing.date, trend: newTrend))
        }
        return points
    }

    /// Interpolates the EWMA trend at an exact lookback date relative to the
    /// newest trend point. Using `last(where: date <= cutoff)` treated a point
    /// from e.g. 18 days ago as if it were exactly 14 days old and exaggerated
    /// both the forecast rate and TDEE backout.
    static func trendValue(daysAgo: Int, in points: [TrendPoint]) -> Double? {
        guard daysAgo >= 0, let latest = points.last else { return nil }
        guard let targetDate = Calendar.current.date(byAdding: .day, value: -daysAgo, to: latest.date),
              let first = points.first,
              targetDate >= first.date else { return nil }

        if targetDate >= latest.date { return latest.trend }
        if let exact = points.first(where: { $0.date == targetDate }) {
            return exact.trend
        }

        guard let before = points.last(where: { $0.date < targetDate }),
              let after = points.first(where: { $0.date > targetDate }) else {
            return nil
        }

        let fullSpan = after.date.timeIntervalSince(before.date)
        guard fullSpan > 0 else { return before.trend }
        let elapsed = targetDate.timeIntervalSince(before.date)
        let fraction = min(1, max(0, elapsed / fullSpan))
        return before.trend + (after.trend - before.trend) * fraction
    }

    static func trendChange(overDays days: Int, in points: [TrendPoint]) -> Double? {
        guard let latest = points.last,
              let past = trendValue(daysAgo: days, in: points) else { return nil }
        return latest.trend - past
    }

    private static func daysBetween(_ a: Date, _ b: Date) -> Int {
        let cal = Calendar.current
        let comps = cal.dateComponents([.day], from: a, to: b)
        return comps.day ?? 0
    }
}
