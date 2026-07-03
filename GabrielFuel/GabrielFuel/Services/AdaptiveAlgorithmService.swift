import Foundation

/// Pure-functional namespace. No instances, no state, no SwiftData access. All inputs
/// arrive as primitives or value snapshots; all outputs are value types. This keeps
/// the algorithm fully unit-testable and deterministic.
enum AdaptiveAlgorithmService {

    /// Energy density assumption for both TDEE backout and target-forward (consistent: §7.3 of spec).
    static let kcalPerKg: Double = 7700

    // MARK: - TDEE Estimation

    /// Tier 1 (best): rolling 14d TDEE from user's own data.
    /// Returns nil if logs are empty (signals: fall back to lower tier).
    static func tdeeFromUserData(logs14d: [LogEntry], trendChange14d: Double) -> Double? {
        guard !logs14d.isEmpty else { return nil }
        // Average per logged DAY, not per LogEntry — dividing by the row count
        // collapsed a 4-meals-a-day user's 2000 kcal/d intake to "500 kcal", and
        // Tier-1 activation feeds this straight into dailyCalorieGoal. Days the
        // user didn't log are excluded (they were unlogged, not zero-calorie).
        let avgCal = logs14d.reduce(0.0) { $0 + $1.calories } / Double(uniqueLogDays(logs14d))
        return avgCal - (trendChange14d * kcalPerKg) / 14.0
    }
}

extension AdaptiveAlgorithmService {
    /// Tier 2: Apple Watch energy data. Both arrays must have ≥14 daily samples.
    static func tdeeFromHealthKitEnergy(basal14d: [Double], active14d: [Double]) -> Double? {
        guard basal14d.count >= 14, active14d.count >= 14 else { return nil }
        let basalMean = basal14d.suffix(14).reduce(0, +) / 14
        let activeMean = active14d.suffix(14).reduce(0, +) / 14
        return basalMean + activeMean
    }

    /// Tier 3: BMR × step-based multiplier.
    static func tdeeFromSteps(
        sex: Sex, weightKg: Double, heightCm: Double, ageYears: Int, medianSteps: Int
    ) -> Double {
        let bmr = MifflinStJeor.bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, ageYears: ageYears)
        return bmr * StepMultiplier.multiplier(for: medianSteps)
    }

    /// Tier 4: Pure Mifflin × 1.5 generic activity factor.
    static func tdeeFallbackMifflin(
        sex: Sex, weightKg: Double, heightCm: Double, ageYears: Int
    ) -> Double {
        let bmr = MifflinStJeor.bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, ageYears: ageYears)
        return bmr * 1.5
    }
}

extension AdaptiveAlgorithmService {
    enum ConfidenceResult: Equatable {
        case pass
        case fail(ReasonCode)
    }

    /// Returns .pass when all three data-quality thresholds are met. On failure, returns
    /// the FIRST failing condition (priority: weighings → log days → variance).
    static func confidenceGate(
        weighingsCount7d: Int,
        logDaysCount7d: Int,
        trendStddev7d: Double?
    ) -> ConfidenceResult {
        if weighingsCount7d < 4 { return .fail(.insufficientWeighings) }
        if logDaysCount7d < 5 { return .fail(.insufficientLogDays) }
        if let stddev = trendStddev7d, stddev >= 1.5 { return .fail(.highVariance) }
        return .pass
    }
}

extension AdaptiveAlgorithmService {
    static let maxAdjustmentPerWeek: Double = 150
    static let quantizationStep: Double = 25

    struct AdjustmentResult: Equatable {
        let newTarget: Double          // Quantized, clamped
        let adjustment: Double         // Clamped (always in [-150, 150])
        let rawAdjustment: Double      // Pre-clamp
        let multiWeekConvergence: Bool // True if rawAdjustment exceeded cap
    }

    /// Compute weekly target adjustment. Caller passes already-validated TDEE estimate
    /// and current target. Output is always 25-kcal-quantized.
    static func computeAdjustment(
        tdeeEstimate: Double,
        currentTarget: Double,
        goalRateKgPerWeek: Double
    ) -> AdjustmentResult {
        let rawTarget = tdeeEstimate + (goalRateKgPerWeek * kcalPerKg) / 7
        let rawAdjustment = rawTarget - currentTarget
        let clampedAdjustment = max(-maxAdjustmentPerWeek, min(maxAdjustmentPerWeek, rawAdjustment))
        let newTargetUnquantized = currentTarget + clampedAdjustment
        let quantized = quantizeTo25(newTargetUnquantized)
        return AdjustmentResult(
            newTarget: quantized,
            adjustment: quantized - currentTarget,
            rawAdjustment: rawAdjustment,
            multiWeekConvergence: abs(rawAdjustment) > maxAdjustmentPerWeek
        )
    }

    /// Round to nearest 25-kcal step.
    static func quantizeTo25(_ value: Double) -> Double {
        return (value / quantizationStep).rounded() * quantizationStep
    }
}

extension AdaptiveAlgorithmService {
    /// Plateau = no trend movement over 28d while user is actively cutting/bulking.
    /// Maintain mode never triggers plateau (no movement is the goal).
    static func isPlateau(trendChange28d: Double, mode: GoalMode, hasFullHistory: Bool) -> Bool {
        guard hasFullHistory else { return false }
        guard mode != .maintain else { return false }
        return abs(trendChange28d) < 0.1
    }
}

extension AdaptiveAlgorithmService {
    enum Forecast: Equatable {
        case historyTooShort                 // <14d trend
        case trendStable                     // |effective_rate| < 0.05 kg/wk
        case trendOpposed                    // Sign mismatch with goal
        case rateOnly(kgPerWeek: Double)     // No target_weight set
        case eta(weeks: Double, kgPerWeek: Double)
    }

    /// Forecast for display only — uses effective rate (last 14d slope), not goal rate.
    /// Returns .historyTooShort when trend14dAgo is nil.
    static func computeForecast(
        trendToday: Double,
        trend14dAgo: Double?,
        targetWeight: Double?,
        goalRateKgPerWeek: Double
    ) -> Forecast {
        guard let trend14dAgo = trend14dAgo else { return .historyTooShort }
        let effectiveRate = (trendToday - trend14dAgo) / 2.0  // 14d = 2wk

        if abs(effectiveRate) < 0.05 { return .trendStable }
        if effectiveRate.sign != goalRateKgPerWeek.sign && goalRateKgPerWeek != 0 {
            return .trendOpposed
        }

        guard let target = targetWeight else {
            return .rateOnly(kgPerWeek: effectiveRate)
        }

        let weightDelta = abs(trendToday - target)
        let etaWeeks = weightDelta / abs(effectiveRate)
        return .eta(weeks: etaWeeks, kgPerWeek: effectiveRate)
    }
}

extension AdaptiveAlgorithmService {
    static let driftThreshold: Double = 300

    /// True when |current − previous| exceeds drift threshold; false when previous is nil.
    static func tdeeDriftDetected(current: Double, previous: Double?) -> Bool {
        guard let previous = previous else { return false }
        return abs(current - previous) > driftThreshold
    }
}

extension AdaptiveAlgorithmService {
    /// Population standard deviation. Returns 0 for empty arrays (avoids NaN propagation).
    static func standardDeviation(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        return variance.squareRoot()
    }

    /// Counts distinct calendar days (start-of-day normalized) in a log array.
    static func uniqueLogDays(_ logs: [LogEntry]) -> Int {
        let calendar = Calendar.current
        let days = Set(logs.map { calendar.startOfDay(for: $0.date) })
        return days.count
    }
}

extension AdaptiveAlgorithmService {
    /// Top-level orchestrator. Pulls in raw data, runs confidence gate, computes
    /// adjustment, attaches reason code. Caller passes already-fetched arrays —
    /// the function is still pure.
    static func computeWeeklyCheckin(
        weighings: [WeightEntry],
        logs: [LogEntry],
        currentTarget: Double,
        goalRateKgPerWeek: Double,
        mode: GoalMode
    ) -> AdjustmentSuggestion {
        let calendar = Calendar.current
        let today = Date()
        let cutoff7d = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let cutoff14d = calendar.date(byAdding: .day, value: -14, to: today) ?? today

        // Slice the windows
        let weighings7d = weighings.filter { $0.date >= cutoff7d }
        let logs14d = logs.filter { $0.date >= cutoff14d }
        let weighings7dValues = weighings7d.map(\.weight)
        let logDays7d = uniqueLogDays(logs.filter { $0.date >= cutoff7d })
        let stddev7d = standardDeviation(weighings7dValues)

        // Compute trend points and find 14d-ago value
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend
        let trendAt14dAgo = trendPoints.last(where: { $0.date <= cutoff14d })?.trend
        let trendChange14d: Double? = (trendToday != nil && trendAt14dAgo != nil)
            ? (trendToday! - trendAt14dAgo!) : nil

        let snapshot = DataSnapshot(
            trendWeight: trendToday,
            trendChange14d: trendChange14d,
            // Per logged day, matching tdeeFromUserData (per-entry would show a
            // 4-meals-a-day user "500 kcal" in the check-in card).
            avgCaloriesLogged14d: logs14d.isEmpty ? nil : logs14d.reduce(0.0) { $0 + $1.calories } / Double(uniqueLogDays(logs14d)),
            tdeeEstimate: nil,
            weighingsCount7d: weighings7d.count,
            logDaysCount7d: logDays7d,
            trendStddev7d: weighings7dValues.count >= 2 ? stddev7d : nil
        )

        // Confidence gate
        let gate = confidenceGate(
            weighingsCount7d: weighings7d.count,
            logDaysCount7d: logDays7d,
            trendStddev7d: snapshot.trendStddev7d
        )
        if case .fail(let reason) = gate {
            return AdjustmentSuggestion(
                suggestedTarget: nil,
                oldTarget: currentTarget,
                kcalDiff: nil,
                reasonCode: reason,
                multiWeekConvergence: false,
                dataSnapshot: snapshot
            )
        }

        // TDEE Tier 1
        guard let tdeeEstimate = tdeeFromUserData(logs14d: logs14d, trendChange14d: trendChange14d ?? 0) else {
            return AdjustmentSuggestion(
                suggestedTarget: nil, oldTarget: currentTarget, kcalDiff: nil,
                reasonCode: .insufficientLogDays,
                multiWeekConvergence: false, dataSnapshot: snapshot
            )
        }

        let snapshotWithTDEE = DataSnapshot(
            trendWeight: snapshot.trendWeight,
            trendChange14d: snapshot.trendChange14d,
            avgCaloriesLogged14d: snapshot.avgCaloriesLogged14d,
            tdeeEstimate: tdeeEstimate,
            weighingsCount7d: snapshot.weighingsCount7d,
            logDaysCount7d: snapshot.logDaysCount7d,
            trendStddev7d: snapshot.trendStddev7d
        )

        // Compute adjustment
        let adj = computeAdjustment(
            tdeeEstimate: tdeeEstimate,
            currentTarget: currentTarget,
            goalRateKgPerWeek: goalRateKgPerWeek
        )

        // Reason code: classify based on rawAdjustment direction & magnitude
        let reason: ReasonCode = {
            if abs(adj.rawAdjustment) < 25 { return .trendOnTrack }
            if adj.rawAdjustment < 0 { return .trendLag }
            return .trendOverpace
        }()

        return AdjustmentSuggestion(
            suggestedTarget: adj.newTarget,
            oldTarget: currentTarget,
            kcalDiff: adj.adjustment,
            reasonCode: reason,
            multiWeekConvergence: adj.multiWeekConvergence,
            dataSnapshot: snapshotWithTDEE
        )
    }
}
