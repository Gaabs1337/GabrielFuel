import XCTest
@testable import GabrielFuel

final class AdaptiveAlgorithmServiceTests: XCTestCase {
    // MARK: TDEE estimation (Tier 1)

    func test_tdee_tier1_simple_no_weight_change() throws {
        // User logs 2200 kcal/day for 14 days, no weight change → TDEE = 2200
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let trend14dAgo = 80.0
        let trendToday = 80.0
        let tdee = try XCTUnwrap(AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: trendToday - trend14dAgo
        ))
        XCTAssertEqual(tdee, 2200.0, accuracy: 1)
    }

    func test_tdee_tier1_500g_loss_in_14d_at_2200kcal() throws {
        // 14d × 2200 logged, lost 0.5 kg → TDEE = 2200 + (0.5 * 7700)/14 = 2475
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let tdee = try XCTUnwrap(AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: -0.5
        ))
        XCTAssertEqual(tdee, 2475.0, accuracy: 1)
    }

    func test_tdee_tier1_returns_nil_with_too_few_logs() {
        let logs: [LogEntry] = []
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(logs14d: logs, trendChange14d: 0)
        XCTAssertNil(tdee)
    }

    func test_tdee_tier1_averages_per_day_not_per_entry() throws {
        // 4 meals × 500 kcal every day for 14 days = 2000 kcal/day intake,
        // no weight change → TDEE = 2000. The old per-entry average collapsed
        // this to 500 kcal and Tier-1 activation derived a negative goal from it.
        let logs = (0..<14).flatMap { day in
            (0..<4).map { _ in
                LogEntry(foodName: "x", calories: 500, mealType: .lunch,
                         date: TestDates.dateFor(daysAgo: 14 - day))
            }
        }
        let tdee = try XCTUnwrap(AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: 0
        ))
        XCTAssertEqual(tdee, 2000.0, accuracy: 1)
    }
}

enum TestDates {
    static func dateFor(daysAgo: Int) -> Date {
        Calendar.current.startOfDay(for: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)))
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: TDEE Tier 2 (Apple Watch)

    func test_tdee_tier2_sums_basal_and_active() throws {
        // 14d × 1700 basal + 14d × 500 active → mean = 2200
        let basal = Array(repeating: 1700.0, count: 14)
        let active = Array(repeating: 500.0, count: 14)
        let tdee = try XCTUnwrap(AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active))
        XCTAssertEqual(tdee, 2200.0, accuracy: 0.01)
    }

    func test_tdee_tier2_returns_nil_with_fewer_than_14d() {
        let basal = Array(repeating: 1700.0, count: 13)
        let active = Array(repeating: 500.0, count: 13)
        let tdee = AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active)
        XCTAssertNil(tdee)
    }

    func test_tdee_tier2_returns_nil_when_healthkit_has_no_energy_data() {
        // iPhone-only user / denied read access: dailySums zero-pads every day.
        let zeros = Array(repeating: 0.0, count: 14)
        XCTAssertNil(AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: zeros, active14d: zeros),
                     "all-zero Health data must fall back to a lower tier, not yield TDEE 0")
        // Active energy only (iPhone motion) without basal is not a TDEE either.
        let active = Array(repeating: 300.0, count: 14)
        XCTAssertNil(AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: zeros, active14d: active))
    }

    func test_tdee_tier2_returns_nil_with_too_few_watch_days() {
        // Watch worn on 9 of 14 days → below the 10-day minimum.
        let basal = Array(repeating: 1700.0, count: 9) + Array(repeating: 0.0, count: 5)
        let active = Array(repeating: 500.0, count: 14)
        XCTAssertNil(AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active))
    }

    func test_tdee_tier2_averages_only_watch_measured_days() throws {
        // 11 full days + 3 zero-padded / partial-wear days must not dilute the mean.
        let basal = Array(repeating: 1700.0, count: 11) + [0, 0, 400]
        let active = Array(repeating: 500.0, count: 11) + [0, 0, 50]
        let tdee = try XCTUnwrap(AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active))
        XCTAssertEqual(tdee, 2200, accuracy: 0.01)
    }

    // MARK: TDEE Tier 3 (steps + BMR)

    func test_tdee_tier3_male_8000_steps() {
        // BMR(male, 80kg, 180cm, 30y) = 1780
        // 8000 steps → multiplier 1.50 → TDEE = 2670
        let tdee = AdaptiveAlgorithmService.tdeeFromSteps(
            sex: .male, weightKg: 80, heightCm: 180, ageYears: 30, medianSteps: 8000
        )
        XCTAssertEqual(tdee, 2670, accuracy: 0.01)
    }

    // MARK: TDEE Tier 4 (Mifflin × 1.5 fallback)

    func test_tdee_tier4_male_pure_mifflin_15x() {
        // BMR(male, 80kg, 180cm, 30y) = 1780, × 1.5 = 2670
        let tdee = AdaptiveAlgorithmService.tdeeFallbackMifflin(
            sex: .male, weightKg: 80, heightCm: 180, ageYears: 30
        )
        XCTAssertEqual(tdee, 2670, accuracy: 0.01)
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: End-to-end weekly feedback

    func test_weeklyCheckin_fasterLoss_recommends_more_not_less() {
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 28, startWeight: 84, dailyChange: -0.11),
            logs: completeLogs(days: 14, dailyCalories: 2_000),
            currentTarget: 2_100,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )

        XCTAssertEqual(result.reasonCode, .trendOverpace)
        XCTAssertGreaterThanOrEqual(result.suggestedTarget ?? 0, 2_100)
        XCTAssertGreaterThanOrEqual(result.kcalDiff ?? -1, 0)
    }

    func test_weeklyCheckin_slowerLoss_recommends_smallReduction() {
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 28, startWeight: 84, dailyChange: -0.02),
            logs: completeLogs(days: 14, dailyCalories: 2_100),
            currentTarget: 2_100,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )

        XCTAssertEqual(result.reasonCode, .trendLag)
        XCTAssertLessThanOrEqual(result.suggestedTarget ?? 9_999, 2_100)
        XCTAssertLessThanOrEqual(result.kcalDiff ?? 1, 0)
    }

    func test_weeklyCheckin_waits_for_full14DayTrend() {
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 12, startWeight: 84, dailyChange: -0.05),
            logs: completeLogs(days: 12, dailyCalories: 2_100),
            currentTarget: 2_100,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )

        XCTAssertNil(result.suggestedTarget)
        XCTAssertEqual(result.reasonCode, .insufficientHistory)
    }

    private func linearWeighings(days: Int, startWeight: Double, dailyChange: Double) -> [WeightEntry] {
        (0..<days).map { index in
            WeightEntry(
                weight: startWeight + Double(index) * dailyChange,
                date: TestDates.dateFor(daysAgo: days - 1 - index)
            )
        }
    }

    private func completeLogs(days: Int, dailyCalories: Double) -> [LogEntry] {
        (0..<days).map { daysAgo in
            LogEntry(
                foodName: "Tageslog",
                calories: dailyCalories,
                mealType: .lunch,
                date: TestDates.dateFor(daysAgo: daysAgo)
            )
        }
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: Confidence gate

    func test_confidence_gate_passes_when_all_three_thresholds_met() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 4, logDaysCount7d: 5, trendStddev7d: 1.0
        )
        XCTAssertEqual(result, .pass)
    }

    func test_confidence_gate_fails_on_few_weighings() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 3, logDaysCount7d: 5, trendStddev7d: 1.0
        )
        XCTAssertEqual(result, .fail(.insufficientWeighings))
    }

    func test_confidence_gate_fails_on_few_log_days() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 4, logDaysCount7d: 4, trendStddev7d: 1.0
        )
        XCTAssertEqual(result, .fail(.insufficientLogDays))
    }

    func test_confidence_gate_fails_on_high_variance() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 4, logDaysCount7d: 5, trendStddev7d: 1.6
        )
        XCTAssertEqual(result, .fail(.highVariance))
    }

    func test_confidence_gate_priority_weighings_first() {
        // All three fail — first-failure wins (weighings is checked first)
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 0, logDaysCount7d: 0, trendStddev7d: 5.0
        )
        XCTAssertEqual(result, .fail(.insufficientWeighings))
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: Weekly adjustment

    func test_adjustment_zero_when_on_track() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, goalRateKgPerWeek: -0.5, observedRateKgPerWeek: -0.55
        )
        XCTAssertEqual(result.newTarget, 2200, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, 0, accuracy: 0.01)
        XCTAssertFalse(result.multiWeekConvergence)
    }

    func test_adjustment_clamped_at_minus_150_when_cut_is_too_slow() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, goalRateKgPerWeek: -0.5, observedRateKgPerWeek: -0.1
        )
        XCTAssertEqual(result.newTarget, 2050, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, -150, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_adjustment_clamped_at_plus_150_when_cut_is_too_fast() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, goalRateKgPerWeek: -0.5, observedRateKgPerWeek: -1.0
        )
        XCTAssertEqual(result.newTarget, 2350, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_faster_weight_loss_never_recommends_fewer_calories() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, goalRateKgPerWeek: -0.5, observedRateKgPerWeek: -0.72
        )
        XCTAssertGreaterThanOrEqual(result.adjustment, 0)
        XCTAssertEqual(result.newTarget, 2325, accuracy: 0.01)
    }

    func test_bulk_too_slow_recommends_more_calories() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2600, goalRateKgPerWeek: 0.3, observedRateKgPerWeek: 0.05
        )
        XCTAssertGreaterThan(result.adjustment, 0)
    }

    func test_automatic_target_never_below_floor() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 1225, goalRateKgPerWeek: -1.0, observedRateKgPerWeek: 0.2
        )
        XCTAssertEqual(result.newTarget, 1200)
    }

    func test_adjustment_quantized_to_25() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, goalRateKgPerWeek: -0.5, observedRateKgPerWeek: -0.72
        )
        XCTAssertEqual(result.newTarget.truncatingRemainder(dividingBy: 25), 0, accuracy: 0.01)
    }

    func test_adjustment_quantization_rounds_correctly() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2213, goalRateKgPerWeek: -0.5, observedRateKgPerWeek: -0.2
        )
        XCTAssertEqual(result.newTarget, 2075, accuracy: 0.01)
    }

    func test_quantize_to_25() {
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2050), 2050)
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2061), 2050)
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2063), 2075)
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2075), 2075)
    }
}

extension AdaptiveAlgorithmServiceTests {
    func test_plateau_false_when_history_under_28d() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: -0.05, mode: .cut, hasFullHistory: false
        )
        XCTAssertFalse(result)
    }

    func test_plateau_false_in_maintain_mode() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: 0.0, mode: .maintain, hasFullHistory: true
        )
        XCTAssertFalse(result)
    }

    func test_plateau_true_when_cut_and_no_movement() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: -0.05, mode: .cut, hasFullHistory: true
        )
        XCTAssertTrue(result)
    }

    func test_plateau_false_when_cut_and_losing() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: -0.4, mode: .cut, hasFullHistory: true
        )
        XCTAssertFalse(result)
    }

    func test_plateau_threshold_exact_boundary() {
        let plateau = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: 0.099, mode: .cut, hasFullHistory: true
        )
        let notPlateau = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: 0.1, mode: .cut, hasFullHistory: true
        )
        XCTAssertTrue(plateau)
        XCTAssertFalse(notPlateau)
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: Forecast

    func test_forecast_unavailable_with_short_history() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 80, trend14dAgo: nil, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .historyTooShort)
    }

    func test_forecast_stable_when_rate_near_zero() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 80, trend14dAgo: 80, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .trendStable)
    }

    func test_forecast_opposed_when_signs_differ() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 80.4, trend14dAgo: 80.0, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .trendOpposed)
    }

    func test_forecast_returns_eta_when_on_track() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 79.16, trend14dAgo: 80.0, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        if case .etaRange(let window) = result {
            // remaining = trendToday - targetWeight = 4.16 kg, rate = 0.84/14*7 = 0.42 kg/wk → ~9.9 wk
            XCTAssertEqual(window.likelyWeeks, 4.16 / 0.42, accuracy: 0.5)
            XCTAssertLessThan(window.earliestWeeks, window.likelyWeeks)
            XCTAssertGreaterThan(window.latestWeeks, window.likelyWeeks)
        } else {
            XCTFail("Expected .etaRange, got \(result)")
        }
    }

    func test_forecast_rate_only_when_no_target_weight() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 79.16, trend14dAgo: 80.0, targetWeight: nil, goalRateKgPerWeek: -0.5
        )
        if case .rateOnly(let kgPerWeek) = result {
            XCTAssertEqual(kgPerWeek, -0.42, accuracy: 0.01)
        } else {
            XCTFail("Expected .rateOnly, got \(result)")
        }
    }

    func test_forecast_target_reached_after_crossing_cut_target() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 79.8, trend14dAgo: 80.8, targetWeight: 80, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .targetReached)
    }

    func test_forecast_target_reached_does_not_require14DayHistory() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 79.9,
            trend14dAgo: nil,
            targetWeight: 80,
            goalRateKgPerWeek: -0.5,
            latestMeasuredWeight: 79.8
        )
        XCTAssertEqual(result, .targetReached)
    }

    func test_forecast_latest_measurement_reached_hides_stale_eta() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 80.4,
            trend14dAgo: 81.0,
            targetWeight: 80,
            goalRateKgPerWeek: -0.5,
            latestMeasuredWeight: 79.9
        )
        XCTAssertEqual(result, .targetReached)
    }

    func test_forecast_reports_opposed_when_moving_away_from_open_target() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 81.0, trend14dAgo: 80.5, targetWeight: 80, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .trendOpposed)
    }

    func test_forecast_high_quality_produces_narrower_window_than_low_quality() throws {
        let highEvidence = ForecastEvidence(
            weighInDays14: 12,
            logDays14: 14,
            trendHistoryDays: 42,
            weeklyRateStddev: 0.08
        )
        let lowEvidence = ForecastEvidence(
            weighInDays14: 4,
            logDays14: 5,
            trendHistoryDays: 15,
            weeklyRateStddev: 0.5
        )
        let high = AdaptiveAlgorithmService.computeForecast(
            trendToday: 78,
            trend14dAgo: 79,
            targetWeight: 74,
            goalRateKgPerWeek: -0.5,
            evidence: highEvidence
        )
        let low = AdaptiveAlgorithmService.computeForecast(
            trendToday: 78,
            trend14dAgo: 79,
            targetWeight: 74,
            goalRateKgPerWeek: -0.5,
            evidence: lowEvidence
        )
        guard case .etaRange(let highWindow) = high,
              case .etaRange(let lowWindow) = low else {
            return XCTFail("Expected ETA windows")
        }
        XCTAssertEqual(highWindow.confidence, .high)
        XCTAssertEqual(lowWindow.confidence, .low)
        XCTAssertLessThan(
            highWindow.latestWeeks - highWindow.earliestWeeks,
            lowWindow.latestWeeks - lowWindow.earliestWeeks
        )
    }

    func test_forecast_confidence_requires_history_for_high_label() {
        let denseButShort = ForecastEvidence(
            weighInDays14: 14,
            logDays14: 14,
            trendHistoryDays: 14,
            weeklyRateStddev: 0.05
        )
        XCTAssertEqual(
            AdaptiveAlgorithmService.forecastConfidence(for: denseButShort),
            .medium
        )
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: Weekly review and achieved-goal transitions

    func test_weeklyReview_fasterCut_is_classified_without_causalClaim() {
        let review = AdaptiveAlgorithmService.computeWeeklyReview(
            weighings: linearWeighingsForReview(days: 28, startWeight: 82, dailyChange: -0.10),
            logs: logsForReview(days: 7, dailyCalories: 2_050),
            calorieTarget: 2_200,
            goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(review.pace, .fasterThanPlanned)
        XCTAssertEqual(review.logDays, 7)
        XCTAssertEqual(try XCTUnwrap(review.averageCaloriesPerLoggedDay), 2_050, accuracy: 0.01)
        XCTAssertEqual(review.confidence, .high)
    }

    func test_weeklyReview_with_sparse_data_reports_low_confidence() {
        let review = AdaptiveAlgorithmService.computeWeeklyReview(
            weighings: Array(linearWeighingsForReview(days: 8, startWeight: 82, dailyChange: -0.05).suffix(2)),
            logs: logsForReview(days: 2, dailyCalories: 2_100),
            calorieTarget: 2_200,
            goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(review.pace, .insufficientWeightData)
        XCTAssertEqual(review.confidence, .low)
    }

    func test_maintenancePlan_clears_reached_target() {
        let plan = AdaptiveAlgorithmService.maintenancePlan()
        XCTAssertEqual(plan.mode, .maintain)
        XCTAssertEqual(plan.weeklyRateKg, 0)
        XCTAssertNil(plan.targetWeightKg)
    }

    func test_newGoalPlan_assigns_safe_rate_sign_from_target_direction() throws {
        let cut = try XCTUnwrap(AdaptiveAlgorithmService.newGoalPlan(
            currentWeightKg: 80,
            targetWeightKg: 75,
            rateMagnitudeKgPerWeek: 0.5
        ))
        let bulk = try XCTUnwrap(AdaptiveAlgorithmService.newGoalPlan(
            currentWeightKg: 80,
            targetWeightKg: 85,
            rateMagnitudeKgPerWeek: 0.25
        ))
        XCTAssertEqual(cut.mode, .cut)
        XCTAssertEqual(cut.weeklyRateKg, -0.5)
        XCTAssertEqual(bulk.mode, .bulk)
        XCTAssertEqual(bulk.weeklyRateKg, 0.25)
    }

    func test_newGoalPlan_rejects_near_identical_or_nonfinite_target() {
        XCTAssertNil(AdaptiveAlgorithmService.newGoalPlan(
            currentWeightKg: 80,
            targetWeightKg: 80.1,
            rateMagnitudeKgPerWeek: 0.3
        ))
        XCTAssertNil(AdaptiveAlgorithmService.newGoalPlan(
            currentWeightKg: 80,
            targetWeightKg: .infinity,
            rateMagnitudeKgPerWeek: 0.3
        ))
        XCTAssertNil(AdaptiveAlgorithmService.newGoalPlan(
            currentWeightKg: 80,
            targetWeightKg: 20,
            rateMagnitudeKgPerWeek: 0.3
        ))
        XCTAssertNil(AdaptiveAlgorithmService.newGoalPlan(
            currentWeightKg: 80,
            targetWeightKg: 85,
            rateMagnitudeKgPerWeek: 0.3,
            intendedMode: .cut
        ))
    }

    private func linearWeighingsForReview(
        days: Int,
        startWeight: Double,
        dailyChange: Double
    ) -> [WeightEntry] {
        (0..<days).map { index in
            WeightEntry(
                weight: startWeight + Double(index) * dailyChange,
                date: TestDates.dateFor(daysAgo: days - 1 - index)
            )
        }
    }

    private func logsForReview(days: Int, dailyCalories: Double) -> [LogEntry] {
        (0..<days).map { daysAgo in
            LogEntry(
                foodName: "Tageslog",
                calories: dailyCalories,
                mealType: .lunch,
                date: TestDates.dateFor(daysAgo: daysAgo)
            )
        }
    }
}

extension AdaptiveAlgorithmServiceTests {
    func test_drift_false_when_within_300() {
        XCTAssertFalse(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: 2275))
        XCTAssertFalse(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: 2200))
    }

    func test_drift_true_when_exceeds_300() {
        XCTAssertTrue(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: 2150))
        XCTAssertTrue(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2200, previous: 2600))
    }

    func test_drift_false_when_no_previous() {
        XCTAssertFalse(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: nil))
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: Statistics helpers

    func test_stddev_of_constant_is_zero() {
        XCTAssertEqual(AdaptiveAlgorithmService.standardDeviation([80, 80, 80, 80]), 0, accuracy: 0.001)
    }

    func test_stddev_population() {
        // Population stddev of [78, 80, 82] = sqrt(((-2)² + 0 + 2²)/3) = sqrt(8/3) ≈ 1.633
        let stddev = AdaptiveAlgorithmService.standardDeviation([78, 80, 82])
        XCTAssertEqual(stddev, 1.633, accuracy: 0.01)
    }

    func test_stddev_empty_returns_zero() {
        XCTAssertEqual(AdaptiveAlgorithmService.standardDeviation([]), 0, accuracy: 0.001)
    }

    func test_unique_log_days_counts_distinct_dates() {
        let date1 = TestDates.dateFor(daysAgo: 1)
        let date2 = TestDates.dateFor(daysAgo: 2)
        let logs = [
            LogEntry(foodName: "x", calories: 100, mealType: .breakfast, date: date1),
            LogEntry(foodName: "y", calories: 200, mealType: .lunch, date: date1),
            LogEntry(foodName: "z", calories: 300, mealType: .dinner, date: date2)
        ]
        XCTAssertEqual(AdaptiveAlgorithmService.uniqueLogDays(logs), 2)
    }
}
