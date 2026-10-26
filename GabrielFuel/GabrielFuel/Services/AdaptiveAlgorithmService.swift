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
    /// A day only counts as watch-measured when its resting energy is at least this
    /// high. `dailySums` zero-pads days without samples, and a watch worn for part of
    /// a day reports a fraction of real basal — both would drag the mean toward 0.
    static let minimumPlausibleBasalPerDay: Double = 800
    /// Minimum watch-measured days in the 14-day window before Tier 2 is trusted.
    static let minimumHealthKitEnergyDays = 10

    /// Tier 2: Apple Watch energy data. Both arrays must have ≥14 daily samples.
    /// Returns nil (→ fall back to steps / Mifflin) when fewer than
    /// `minimumHealthKitEnergyDays` days carry plausible basal energy — e.g. an
    /// iPhone-only user or denied read access, where HealthKit yields all zeros and
    /// the old plain mean produced TDEE ≈ 0 and a negative calorie goal.
    static func tdeeFromHealthKitEnergy(basal14d: [Double], active14d: [Double]) -> Double? {
        guard basal14d.count >= 14, active14d.count >= 14 else { return nil }
        let days = zip(basal14d.suffix(14), active14d.suffix(14))
            .filter { $0.0 >= minimumPlausibleBasalPerDay }
        guard days.count >= minimumHealthKitEnergyDays else { return nil }
        let total = days.reduce(0.0) { $0 + $1.0 + max(0, $1.1) }
        return total / Double(days.count)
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
    /// Ignore tiny differences that are indistinguishable from normal water/
    /// measurement noise even after EWMA smoothing.
    static let rateDeadbandKgPerWeek: Double = 0.10
    /// Correct half of the observed rate error per check-in. This damps the
    /// controller so a single unusual fortnight cannot whipsaw the calorie goal.
    static let rateControllerGain: Double = 0.50
    static let minimumAutomaticTarget: Double = 1_200

    struct AdjustmentResult: Equatable {
        let newTarget: Double          // Quantized, clamped
        let adjustment: Double         // Clamped (always in [-150, 150])
        let rawAdjustment: Double      // Pre-clamp
        let multiWeekConvergence: Bool // True if rawAdjustment exceeded cap
    }

    /// Feedback-controller adjustment based on what the body-weight trend actually
    /// did versus the requested rate. This deliberately does not jump toward an
    /// absolute TDEE-derived target: doing that could recommend fewer calories even
    /// while a user was losing faster than planned whenever actual intake differed
    /// from the stored target.
    ///
    /// Sign safety is inherent in `goalRate - observedRate`:
    /// - cut faster than planned → positive kcal adjustment
    /// - cut slower than planned → negative kcal adjustment
    /// - bulk faster than planned → negative kcal adjustment
    /// - bulk slower than planned → positive kcal adjustment
    static func computeAdjustment(
        currentTarget: Double,
        goalRateKgPerWeek: Double,
        observedRateKgPerWeek: Double
    ) -> AdjustmentResult {
        let rateError = goalRateKgPerWeek - observedRateKgPerWeek
        let rawAdjustment: Double
        if abs(rateError) <= rateDeadbandKgPerWeek {
            rawAdjustment = 0
        } else {
            rawAdjustment = rateError * kcalPerKg / 7 * rateControllerGain
        }
        let clampedAdjustment = max(-maxAdjustmentPerWeek, min(maxAdjustmentPerWeek, rawAdjustment))
        let newTargetUnquantized = max(minimumAutomaticTarget, currentTarget + clampedAdjustment)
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
        case targetReached                   // Target crossed in the intended direction
        case trendStable                     // |effective_rate| < 0.05 kg/wk
        case trendOpposed                    // Sign mismatch with goal
        case rateOnly(kgPerWeek: Double)     // No target_weight set
        case etaRange(ForecastWindow)
    }

    /// Forecast for display only — uses effective rate (last 14d slope), not goal rate.
    /// Returns .historyTooShort when trend14dAgo is nil.
    static func computeForecast(
        trendToday: Double,
        trend14dAgo: Double?,
        targetWeight: Double?,
        goalRateKgPerWeek: Double,
        latestMeasuredWeight: Double? = nil,
        evidence: ForecastEvidence = .unknown
    ) -> Forecast {
        // Reaching the destination is a current-state fact and must not be hidden
        // behind the 14-day-history requirement used only for projecting an ETA.
        if let target = targetWeight {
            if hasReachedTarget(current: trendToday, target: target, goalRateKgPerWeek: goalRateKgPerWeek)
                || latestMeasuredWeight.map({
                    hasReachedTarget(current: $0, target: target, goalRateKgPerWeek: goalRateKgPerWeek)
                }) == true {
                return .targetReached
            }
        }

        guard let trend14dAgo = trend14dAgo else { return .historyTooShort }
        let effectiveRate = (trendToday - trend14dAgo) / 2.0  // 14d = 2wk

        if abs(effectiveRate) < 0.05 { return .trendStable }

        guard let target = targetWeight else {
            if effectiveRate.sign != goalRateKgPerWeek.sign && goalRateKgPerWeek != 0 {
                return .trendOpposed
            }
            return .rateOnly(kgPerWeek: effectiveRate)
        }

        // ETA direction comes from the target itself, not just the setup-rate
        // sign. Once below a cut target the early return above says "reached";
        // if movement is away from the still-open target, no fake positive ETA.
        let remaining = target - trendToday
        guard remaining * effectiveRate > 0 else { return .trendOpposed }
        let etaWeeks = remaining / effectiveRate
        return .etaRange(makeForecastWindow(
            likelyWeeks: etaWeeks,
            kgPerWeek: effectiveRate,
            evidence: evidence
        ))
    }

    /// Grades evidence with explicit minimums. High confidence requires four
    /// weeks of trend history and stable rolling rates; dense recent data alone
    /// cannot earn the strongest label.
    static func forecastConfidence(for evidence: ForecastEvidence) -> ForecastConfidence {
        let variability = evidence.weeklyRateStddev
        if evidence.weighInDays14 >= 10,
           evidence.logDays14 >= 12,
           evidence.trendHistoryDays >= 28,
           variability.map({ $0 <= 0.20 }) == true {
            return .high
        }
        if evidence.weighInDays14 >= 6,
           evidence.logDays14 >= 7,
           evidence.trendHistoryDays >= 14,
           variability.map({ $0 <= 0.40 }) ?? true {
            return .medium
        }
        return .low
    }

    static func makeForecastWindow(
        likelyWeeks: Double,
        kgPerWeek: Double,
        evidence: ForecastEvidence
    ) -> ForecastWindow {
        let confidence = forecastConfidence(for: evidence)
        let uncertainty: Double
        switch confidence {
        case .high: uncertainty = 0.15
        case .medium: uncertainty = 0.30
        case .low: uncertainty = 0.50
        }

        let likely = max(0, likelyWeeks)
        let fastestRate = max(0.05, abs(kgPerWeek) * (1 + uncertainty))
        let slowestRate = max(0.05, abs(kgPerWeek) * (1 - uncertainty))
        let remainingKg = likely * abs(kgPerWeek)
        let earliest = remainingKg / fastestRate
        let latest = min(260, remainingKg / slowestRate)
        return ForecastWindow(
            earliestWeeks: min(earliest, likely),
            likelyWeeks: likely,
            latestWeeks: max(latest, likely),
            kgPerWeek: kgPerWeek,
            confidence: confidence,
            evidence: evidence
        )
    }

    /// Builds evidence relative to the newest trend point, not wall-clock now.
    /// That keeps imported/backfilled histories and tests deterministic.
    static func forecastEvidence(
        weighings: [WeightEntry],
        logs: [LogEntry],
        trendPoints: [TrendWeightCalculator.TrendPoint]
    ) -> ForecastEvidence {
        guard let newest = trendPoints.last else { return .unknown }
        let calendar = Calendar.current
        let referenceDay = calendar.startOfDay(for: newest.date)
        let cutoff14 = calendar.date(byAdding: .day, value: -13, to: referenceDay) ?? referenceDay

        let weighDays = Set(weighings.compactMap { entry -> Date? in
            let day = calendar.startOfDay(for: entry.date)
            return day >= cutoff14 && day <= referenceDay ? day : nil
        }).count
        let logDays = Set(logs.compactMap { entry -> Date? in
            let day = calendar.startOfDay(for: entry.date)
            return day >= cutoff14 && day <= referenceDay ? day : nil
        }).count
        let historyDays: Int = {
            guard let first = trendPoints.first else { return 0 }
            return max(1, (calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: first.date),
                to: referenceDay
            ).day ?? 0) + 1)
        }()

        var rollingRates: [Double] = []
        for newerOffset in stride(from: 0, through: 21, by: 7) {
            guard let newer = TrendWeightCalculator.trendValue(daysAgo: newerOffset, in: trendPoints),
                  let older = TrendWeightCalculator.trendValue(daysAgo: newerOffset + 7, in: trendPoints)
            else { continue }
            rollingRates.append(newer - older)
        }
        let variability = rollingRates.count >= 2 ? standardDeviation(rollingRates) : nil
        return ForecastEvidence(
            weighInDays14: weighDays,
            logDays14: logDays,
            trendHistoryDays: historyDays,
            weeklyRateStddev: variability
        )
    }

    static func hasReachedTarget(
        current: Double,
        target: Double,
        goalRateKgPerWeek: Double
    ) -> Bool {
        if goalRateKgPerWeek < 0 { return current <= target }
        if goalRateKgPerWeek > 0 { return current >= target }
        return abs(current - target) <= 0.1
    }
}

extension AdaptiveAlgorithmService {
    /// Seven-day review. It describes correlation and data coverage only; workout
    /// context is rendered separately and never used to claim a causal explanation.
    static func computeWeeklyReview(
        weighings: [WeightEntry],
        logs: [LogEntry],
        calorieTarget: Double,
        goalRateKgPerWeek: Double,
        referenceDate: Date = Date()
    ) -> WeeklyReviewSummary {
        let calendar = Calendar.current
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        let referenceDay = calendar.startOfDay(for: referenceDate)
        let cutoff = calendar.date(byAdding: .day, value: -6, to: referenceDay) ?? referenceDay
        let reviewLogs = logs.filter {
            let day = calendar.startOfDay(for: $0.date)
            return day >= cutoff && day <= referenceDay
        }
        let logDays = uniqueLogDays(reviewLogs)
        let weighDays = Set(weighings.compactMap { entry -> Date? in
            let day = calendar.startOfDay(for: entry.date)
            return day >= cutoff && day <= referenceDay ? day : nil
        }).count
        let average = logDays > 0
            ? reviewLogs.reduce(0.0) { $0 + $1.calories } / Double(logDays)
            : nil
        let latestTrendIsCurrent = trend.last.map {
            calendar.startOfDay(for: $0.date) >= cutoff
                && calendar.startOfDay(for: $0.date) <= referenceDay
        } == true
        let observed = latestTrendIsCurrent
            ? TrendWeightCalculator.trendChange(overDays: 7, in: trend)
            : nil

        let pace: WeeklyReviewSummary.Pace = {
            guard let observed else { return .insufficientWeightData }
            if abs(goalRateKgPerWeek) < 0.05 {
                return abs(observed) <= rateDeadbandKgPerWeek ? .maintaining : .oppositeDirection
            }
            if observed.sign != goalRateKgPerWeek.sign { return .oppositeDirection }
            let error = abs(observed) - abs(goalRateKgPerWeek)
            if abs(error) <= rateDeadbandKgPerWeek { return .onTrack }
            return error > 0 ? .fasterThanPlanned : .slowerThanPlanned
        }()

        let confidence: ForecastConfidence
        if weighDays >= 5 && logDays >= 6 {
            confidence = .high
        } else if weighDays >= 3 && logDays >= 4 {
            confidence = .medium
        } else {
            confidence = .low
        }
        return WeeklyReviewSummary(
            observedRateKgPerWeek: observed,
            goalRateKgPerWeek: goalRateKgPerWeek,
            averageCaloriesPerLoggedDay: average,
            calorieTarget: calorieTarget,
            logDays: logDays,
            weighInDays: weighDays,
            pace: pace,
            confidence: confidence
        )
    }

    static func maintenancePlan() -> GoalTransitionPlan {
        GoalTransitionPlan(mode: .maintain, weeklyRateKg: 0, targetWeightKg: nil)
    }

    static func newGoalPlan(
        currentWeightKg: Double,
        targetWeightKg: Double,
        rateMagnitudeKgPerWeek: Double,
        intendedMode: GoalMode? = nil
    ) -> GoalTransitionPlan? {
        guard currentWeightKg.isFinite,
              targetWeightKg.isFinite,
              rateMagnitudeKgPerWeek.isFinite,
              (30.0...300.0).contains(targetWeightKg),
              rateMagnitudeKgPerWeek >= 0.05,
              abs(targetWeightKg - currentWeightKg) >= 0.2
        else { return nil }

        let mode: GoalMode = targetWeightKg < currentWeightKg ? .cut : .bulk
        if let intendedMode, intendedMode != mode { return nil }
        let cappedMagnitude: Double
        switch mode {
        case .cut: cappedMagnitude = min(1.0, rateMagnitudeKgPerWeek)
        case .bulk: cappedMagnitude = min(0.5, rateMagnitudeKgPerWeek)
        case .maintain: return nil
        }
        return GoalTransitionPlan(
            mode: mode,
            weeklyRateKg: mode == .cut ? -cappedMagnitude : cappedMagnitude,
            targetWeightKg: targetWeightKg
        )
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
        let cutoff7d = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let cutoff14d = calendar.date(byAdding: .day, value: -13, to: today) ?? today

        // Slice the windows
        let weighings7d = weighings.filter { $0.date >= cutoff7d }
        let logs14d = logs.filter { $0.date >= cutoff14d }
        let weighings7dValues = weighings7d.map(\.weight)
        let logDays7d = uniqueLogDays(logs.filter { $0.date >= cutoff7d })
        let stddev7d = standardDeviation(weighings7dValues)

        // Compute trend points and find 14d-ago value
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend
        let trendChange14d = TrendWeightCalculator.trendChange(overDays: 14, in: trendPoints)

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

        // Four recent weighings can satisfy the weekly confidence gate before a
        // full 14-day trend exists. The previous `?? 0` treated that as stable
        // weight and could immediately recommend a large calorie cut.
        guard let trendChange14d else {
            return AdjustmentSuggestion(
                suggestedTarget: nil,
                oldTarget: currentTarget,
                kcalDiff: nil,
                reasonCode: .insufficientHistory,
                multiWeekConvergence: false,
                dataSnapshot: snapshot
            )
        }

        // TDEE Tier 1
        guard let tdeeEstimate = tdeeFromUserData(logs14d: logs14d, trendChange14d: trendChange14d) else {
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
        let observedRate = trendChange14d / 2
        let adj = computeAdjustment(
            currentTarget: currentTarget,
            goalRateKgPerWeek: goalRateKgPerWeek,
            observedRateKgPerWeek: observedRate
        )

        // Explain progress independently of calorie-adjustment sign so Bulk and
        // Maintain are described correctly too.
        let reason: ReasonCode = {
            if abs(goalRateKgPerWeek - observedRate) <= rateDeadbandKgPerWeek {
                return .trendOnTrack
            }
            if goalRateKgPerWeek != 0, observedRate.sign != goalRateKgPerWeek.sign {
                return .trendOpposed
            }
            if goalRateKgPerWeek == 0 { return .trendOpposed }
            return abs(observedRate) < abs(goalRateKgPerWeek) ? .trendLag : .trendOverpace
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
