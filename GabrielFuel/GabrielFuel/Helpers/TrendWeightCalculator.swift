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
        // One weigh-in per day: a second (evening) sample on the same day would
        // otherwise count as a full extra day of EWMA weight.
        let sorted = morningWeighIns(weighings)
        guard sorted.count >= 5 else { return [] }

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
        let comps = cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b))
        return comps.day ?? 0
    }

    // MARK: - Daily weigh-ins

    /// The first weigh-in of each day, oldest first. Morning weight before eating
    /// is the comparable one; evening readings run 0.5–1 kg heavier.
    static func morningWeighIns(_ weighings: [WeightEntry], calendar: Calendar = .current) -> [WeightEntry] {
        var firstOfDay: [Date: WeightEntry] = [:]
        for entry in weighings {
            let day = calendar.startOfDay(for: entry.date)
            if let current = firstOfDay[day], current.date <= entry.date { continue }
            firstOfDay[day] = entry
        }
        return firstOfDay.values.sorted { $0.date < $1.date }
    }

    // MARK: - Robust rate

    /// Weight change rate measured directly from the weigh-ins, without the
    /// EWMA's ~9-day lag that made a fresh 0.5 kg/week loss read as 0.25.
    struct RateEstimate: Equatable {
        /// kg per week, negative = losing.
        let kgPerWeek: Double
        /// Days with a weigh-in inside the window.
        let weighDays: Int
        /// Days between first and last weigh-in used.
        let spanDays: Int
        /// Approximate standard error of `kgPerWeek` (from the residual spread).
        let standardError: Double
    }

    static let rateWindowDays = 21
    static let minimumRateWeighDays = 8
    static let minimumRateSpanDays = 14

    /// Theil–Sen slope (median of all pairwise slopes) over the morning weigh-ins
    /// of the last `windowDays` days up to `reference`. Robust: a single salty-day
    /// spike barely moves the median, unlike a least-squares line. Returns nil
    /// with fewer than 8 weigh-in days or less than 14 days between first and last.
    static func robustRate(
        weighings: [WeightEntry],
        endingAt reference: Date,
        windowDays: Int = rateWindowDays,
        calendar: Calendar = .current
    ) -> RateEstimate? {
        let end = calendar.startOfDay(for: reference)
        guard let start = calendar.date(byAdding: .day, value: -(windowDays - 1), to: end) else { return nil }
        let days = morningWeighIns(weighings, calendar: calendar).compactMap { entry -> (x: Double, y: Double)? in
            let day = calendar.startOfDay(for: entry.date)
            guard day >= start, day <= end else { return nil }
            let x = Double(calendar.dateComponents([.day], from: start, to: day).day ?? 0)
            return (x, entry.weight)
        }
        guard days.count >= minimumRateWeighDays,
              let first = days.first, let last = days.last,
              Int(last.x - first.x) >= minimumRateSpanDays else { return nil }

        var slopes: [Double] = []
        slopes.reserveCapacity(days.count * days.count / 2)
        for i in 0..<days.count {
            for j in (i + 1)..<days.count where days[j].x != days[i].x {
                slopes.append((days[j].y - days[i].y) / (days[j].x - days[i].x))
            }
        }
        guard let slope = median(slopes) else { return nil }
        let intercept = median(days.map { $0.y - slope * $0.x }) ?? 0
        let residuals = days.map { $0.y - (intercept + slope * $0.x) }
        let meanX = days.reduce(0) { $0 + $1.x } / Double(days.count)
        let sxx = days.reduce(0) { $0 + ($1.x - meanX) * ($1.x - meanX) }
        let residualVariance = residuals.reduce(0) { $0 + $1 * $1 } / Double(max(days.count - 2, 1))
        let standardErrorPerDay = sxx > 0 ? (residualVariance / sxx).squareRoot() : .infinity
        return RateEstimate(
            kgPerWeek: slope * 7,
            weighDays: days.count,
            spanDays: Int(last.x - first.x),
            standardError: standardErrorPerDay * 7
        )
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
