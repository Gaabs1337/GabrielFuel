import Foundation

/// Pure-functional namespace. No instances, no state, no SwiftData access. All inputs
/// arrive as primitives or value snapshots; all outputs are value types. This keeps
/// the algorithm fully unit-testable and deterministic.
enum AdaptiveAlgorithmService {

    /// Energy density assumption for both TDEE backout and target-forward (consistent: §7.3 of spec).
    static let kcalPerKg: Double = 7700

    // MARK: - TDEE Estimation

    /// Tier 1 (best): rolling 14d TDEE from the user's own data.
    ///
    /// Intake is averaged over *complete* logged days only (see `completeDayIntakes`):
    /// a day where only breakfast was logged would otherwise read as a 400-kcal day
    /// and drag the estimate down. Unlogged days are excluded too — unknown, not zero.
    /// Returns nil when fewer than `minimumCompleteDays14d` complete days exist
    /// (signals: fall back to a lower tier / no suggestion this week).
    static func tdeeFromUserData(
        logs14d: [LogEntry],
        trendChange14d: Double,
        referenceTarget: Double
    ) -> Double? {
        let intakes = completeDayIntakes(logs14d, referenceTarget: referenceTarget)
        guard intakes.count >= minimumCompleteDays14d else { return nil }
        let avgIntake = intakes.reduce(0, +) / Double(intakes.count)
        return avgIntake - (trendChange14d * kcalPerKg) / 14.0
    }
}

extension AdaptiveAlgorithmService {
    /// A logged day counts as complete when it reaches this share of the target.
    static let completeDayFraction: Double = 0.5
    /// Complete days needed in the 14-day window before a TDEE estimate is trusted.
    static let minimumCompleteDays14d = 8

    /// Per-day intake totals for days that look completely logged, in no particular
    /// order. The threshold uses at least the global calorie floor so a tiny or
    /// missing target can't make every snack-only day count as complete.
    /// Days the user marked as incomplete (`IncompleteDays`) never count.
    static func completeDayIntakes(
        _ logs: [LogEntry],
        referenceTarget: Double,
        markedIncomplete: Set<String> = IncompleteDays.markedKeys()
    ) -> [Double] {
        let calendar = Calendar.current
        var perDay: [Date: Double] = [:]
        for entry in logs where !markedIncomplete.contains(IncompleteDays.key(for: entry.date, calendar: calendar)) {
            perDay[calendar.startOfDay(for: entry.date), default: 0] += entry.calories
        }
        let threshold = completeDayFraction * max(referenceTarget, minimumCalorieTarget)
        return perDay.values.filter { $0 >= threshold }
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
    /// Weekly cap when the data is clearly trustworthy (see `isHighConfidence`):
    /// a target that is 500 kcal off should not need four weeks to converge.
    static let confidentMaxAdjustmentPerWeek: Double = 300
    static let quantizationStep: Double = 25
    /// Ignore tiny rate differences that are indistinguishable from normal water/
    /// measurement noise even after EWMA smoothing. Used to describe pace.
    static let rateDeadbandKgPerWeek: Double = 0.10
    /// Target changes smaller than this are noise — the goal stays put.
    static let targetDeadbandKcal: Double = 50
    /// Weight of a new 14-day TDEE estimate against the previous one. One unusual
    /// fortnight can move the TDEE by at most half the difference.
    static let tdeeSmoothing: Double = 0.5
    /// The single floor for every calorie target — computed or typed in.
    static let minimumCalorieTarget: Double = 1_200

    struct AdjustmentResult: Equatable {
        let newTarget: Double          // Quantized, clamped, floored
        let adjustment: Double         // newTarget − currentTarget
        let rawAdjustment: Double      // desired − currentTarget, pre-deadband/clamp
        let multiWeekConvergence: Bool // True if rawAdjustment exceeded the weekly cap
    }

    /// Sets the target from energy balance: TDEE plus the deficit/surplus the goal
    /// rate needs. Because the TDEE is backed out of what the user actually ate,
    /// the result is right regardless of adherence — eating 1 500 against a 2 000
    /// target and losing fast yields the target the goal needs, instead of the old
    /// rate controller's blind "+150 because you're losing too fast".
    static func computeAdjustment(
        currentTarget: Double,
        tdeeEstimate: Double,
        goalRateKgPerWeek: Double,
        maxStep: Double = maxAdjustmentPerWeek
    ) -> AdjustmentResult {
        let desired = tdeeEstimate + goalRateKgPerWeek * kcalPerKg / 7
        let rawAdjustment = desired - currentTarget
        let step = abs(rawAdjustment) < targetDeadbandKcal ? 0 : rawAdjustment
        let clamped = max(-maxStep, min(maxStep, step))
        let newTarget = flooredCalorieTarget(quantizeTo25(currentTarget + clamped))
        return AdjustmentResult(
            newTarget: newTarget,
            adjustment: newTarget - currentTarget,
            rawAdjustment: rawAdjustment,
            multiWeekConvergence: abs(rawAdjustment) > maxStep
        )
    }

    /// Bigger weekly steps are allowed only when the evidence is strong on every
    /// axis: dense weigh-ins over three weeks, a tight measured rate (≈ ±130 kcal
    /// of TDEE), most days fully logged, and an earlier estimate to compare with.
    static func isHighConfidence(
        rate: TrendWeightCalculator.RateEstimate?,
        completeDays14d: Int,
        previousTDEE: Double?
    ) -> Bool {
        guard let rate, let previousTDEE, previousTDEE > 0 else { return false }
        return rate.weighDays >= 14
            && rate.spanDays >= 18
            && rate.standardError <= 0.12
            && completeDays14d >= 11
    }

    /// Blends a fresh estimate into the previous one; the first estimate is used as-is.
    static func smoothedTDEE(new estimate: Double, previous: Double?) -> Double {
        guard let previous, previous.isFinite, previous > 0 else { return estimate }
        return previous + tdeeSmoothing * (estimate - previous)
    }

    /// Applies the global floor (and 25-kcal rounding) to any calorie target.
    static func flooredCalorieTarget(_ value: Double) -> Double {
        guard value.isFinite else { return minimumCalorieTarget }
        return max(minimumCalorieTarget, quantizeTo25(value))
    }

    /// Floor for a value the user typed in: same minimum, but kept to the kcal
    /// they chose instead of snapping to 25-kcal steps.
    static func flooredManualTarget(_ value: Double) -> Double {
        guard value.isFinite else { return minimumCalorieTarget }
        return max(minimumCalorieTarget, value.rounded())
    }

    /// Initial target for a freshly estimated TDEE (adaptive setup).
    static func initialTarget(tdee: Double, goalRateKgPerWeek: Double) -> Double {
        flooredCalorieTarget(tdee + goalRateKgPerWeek * kcalPerKg / 7)
    }

    /// Round to nearest 25-kcal step.
    static func quantizeTo25(_ value: Double) -> Double {
        return (value / quantizationStep).rounded() * quantizationStep
    }
}

extension AdaptiveAlgorithmService {
    static let adherenceToleranceKcal: Double = 150
    static let adherenceToleranceFraction: Double = 0.10
    static let minimumCompleteDaysForAdherence = 3

    /// Average intake on complete days of the last 7 minus the current target.
    /// Negative = ate less than the target. nil when too few complete days.
    static func adherenceGap(logs7d: [LogEntry], currentTarget: Double) -> Double? {
        let intakes = completeDayIntakes(logs7d, referenceTarget: currentTarget)
        guard intakes.count >= minimumCompleteDaysForAdherence else { return nil }
        return intakes.reduce(0, +) / Double(intakes.count) - currentTarget
    }

    /// True when the user clearly ate off-target: beyond 150 kcal or 10 %,
    /// whichever is larger.
    static func isAdherenceGap(_ gap: Double, currentTarget: Double) -> Bool {
        abs(gap) > max(adherenceToleranceKcal, adherenceToleranceFraction * currentTarget)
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
        evidence: ForecastEvidence = .unknown,
        measuredRateKgPerWeek: Double? = nil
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

        // Prefer the measured rate (robust slope of the weigh-ins); the 14-day
        // EWMA change lags a fresh rate by ~9 days and is only the fallback.
        let effectiveRate: Double
        if let measuredRateKgPerWeek {
            effectiveRate = measuredRateKgPerWeek
        } else if let trend14dAgo {
            effectiveRate = (trendToday - trend14dAgo) / 2.0  // 14d = 2wk
        } else {
            return .historyTooShort
        }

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
        // Measured rate first (no EWMA lag); the 7-day trend change is the
        // fallback while there are too few weigh-ins for it.
        let observed = latestTrendIsCurrent
            ? (TrendWeightCalculator.robustRate(weighings: weighings, endingAt: referenceDate)?.kgPerWeek
                ?? TrendWeightCalculator.trendChange(overDays: 7, in: trend))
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
    /// Top-level orchestrator. Pulls in raw data, runs confidence gate, estimates
    /// TDEE, sets the target from it and attaches a reason code. Caller passes
    /// already-fetched arrays — the function is still pure (`now` is injectable).
    static func computeWeeklyCheckin(
        weighings: [WeightEntry],
        logs: [LogEntry],
        currentTarget: Double,
        goalRateKgPerWeek: Double,
        mode: GoalMode,
        previousTDEE: Double? = nil,
        now: Date = Date()
    ) -> AdjustmentSuggestion {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let cutoff7d = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        // Intake is averaged over finished days only: at noon today is half
        // logged and would read as a day of eating very little.
        let intakeCutoff7d = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let intakeCutoff14d = calendar.date(byAdding: .day, value: -14, to: today) ?? today

        // Slice the windows (whole calendar days, so a 7 am weigh-in six days ago
        // isn't dropped just because the check-in runs at 9 am).
        let weighings7d = weighings.filter { $0.date >= cutoff7d }
        let logs14d = logs.filter { $0.date >= intakeCutoff14d && $0.date < today }
        let finishedLogs7d = logs14d.filter { $0.date >= intakeCutoff7d }
        let logs7d = logs.filter { $0.date >= cutoff7d }
        let weighings7dValues = weighings7d.map(\.weight)
        let logDays7d = uniqueLogDays(logs7d)
        let stddev7d = standardDeviation(weighings7dValues)
        let completeIntakes14d = completeDayIntakes(logs14d, referenceTarget: currentTarget)

        // Compute trend points and the interpolated 14d change
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend
        // Weight change over 14 days, measured directly from the weigh-ins when
        // there are enough of them; the lagging EWMA change is the fallback.
        let rate = TrendWeightCalculator.robustRate(weighings: weighings, endingAt: now)
        let trendChange14d = rate.map { $0.kgPerWeek * 2 }
            ?? TrendWeightCalculator.trendChange(overDays: 14, in: trendPoints)
        let adherence = adherenceGap(logs7d: finishedLogs7d, currentTarget: currentTarget)

        func snapshot(tdee: Double?) -> DataSnapshot {
            DataSnapshot(
                trendWeight: trendToday,
                trendChange14d: trendChange14d,
                // Per complete logged day, matching tdeeFromUserData.
                avgCaloriesLogged14d: completeIntakes14d.isEmpty
                    ? nil : completeIntakes14d.reduce(0, +) / Double(completeIntakes14d.count),
                tdeeEstimate: tdee,
                weighingsCount7d: weighings7d.count,
                logDaysCount7d: logDays7d,
                trendStddev7d: weighings7dValues.count >= 2 ? stddev7d : nil,
                completeLogDays14d: completeIntakes14d.count,
                adherenceGap7d: adherence
            )
        }

        func noSuggestion(_ reason: ReasonCode) -> AdjustmentSuggestion {
            AdjustmentSuggestion(
                suggestedTarget: nil, oldTarget: currentTarget, kcalDiff: nil,
                reasonCode: reason, multiWeekConvergence: false,
                dataSnapshot: snapshot(tdee: nil)
            )
        }

        // Confidence gate
        if case .fail(let reason) = confidenceGate(
            weighingsCount7d: weighings7d.count,
            logDaysCount7d: logDays7d,
            trendStddev7d: weighings7dValues.count >= 2 ? stddev7d : nil
        ) {
            return noSuggestion(reason)
        }

        // Four recent weighings can satisfy the weekly confidence gate before a
        // full 14-day trend exists. Treating that as "stable weight" could
        // immediately recommend a large calorie change.
        guard let trendChange14d else { return noSuggestion(.insufficientHistory) }

        guard let rawTDEE = tdeeFromUserData(
            logs14d: logs14d, trendChange14d: trendChange14d, referenceTarget: currentTarget
        ) else {
            return noSuggestion(.insufficientLogDays)
        }
        let tdee = smoothedTDEE(new: rawTDEE, previous: previousTDEE)

        // Explain progress. A clear adherence gap is named first: it is why the
        // trend differs from plan, and the new target already accounts for it.
        let observedRate = trendChange14d / 2
        let reason: ReasonCode = {
            if let adherence, isAdherenceGap(adherence, currentTarget: currentTarget) {
                return .adherenceGap
            }
            if abs(goalRateKgPerWeek - observedRate) <= rateDeadbandKgPerWeek {
                return .trendOnTrack
            }
            if goalRateKgPerWeek != 0, observedRate.sign != goalRateKgPerWeek.sign {
                return .trendOpposed
            }
            if goalRateKgPerWeek == 0 { return .trendOpposed }
            return abs(observedRate) < abs(goalRateKgPerWeek) ? .trendLag : .trendOverpace
        }()

        // On pace while eating on target is direct evidence the target works; the
        // model estimate (possibly still pulled by a stale prior) must not override it.
        let adj = reason == .trendOnTrack
            ? AdjustmentResult(
                newTarget: flooredManualTarget(currentTarget),
                adjustment: flooredManualTarget(currentTarget) - currentTarget,
                rawAdjustment: 0,
                multiWeekConvergence: false
            )
            : computeAdjustment(
                currentTarget: currentTarget,
                tdeeEstimate: tdee,
                goalRateKgPerWeek: goalRateKgPerWeek,
                maxStep: isHighConfidence(
                    rate: rate,
                    completeDays14d: completeIntakes14d.count,
                    previousTDEE: previousTDEE
                ) ? confidentMaxAdjustmentPerWeek : maxAdjustmentPerWeek
            )

        return AdjustmentSuggestion(
            suggestedTarget: adj.newTarget,
            oldTarget: currentTarget,
            kcalDiff: adj.adjustment,
            reasonCode: reason,
            multiWeekConvergence: adj.multiWeekConvergence,
            dataSnapshot: snapshot(tdee: tdee)
        )
    }
}
