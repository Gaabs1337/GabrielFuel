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
            logs14d: logs, trendChange14d: trendToday - trend14dAgo, referenceTarget: 2200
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
            logs14d: logs, trendChange14d: -0.5, referenceTarget: 2200
        ))
        XCTAssertEqual(tdee, 2475.0, accuracy: 1)
    }

    func test_tdee_tier1_returns_nil_with_too_few_logs() {
        let logs: [LogEntry] = []
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(logs14d: logs, trendChange14d: 0, referenceTarget: 2000)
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
            logs14d: logs, trendChange14d: 0, referenceTarget: 2000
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

    func test_weeklyCheckin_eatingUnderTarget_doesNotBlindlyRaiseTarget() throws {
        // Target 2000, but the user actually eats 1500 and loses ~0.7 kg/week
        // (goal −0.5). The old rate controller saw "losing too fast" and added
        // +150 kcal. Real TDEE ≈ 1500 + 0.7 × 1100 ≈ 2270 → the goal needs ≈ 1720,
        // so the target must move DOWN, and the card must name the intake gap.
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 35, startWeight: 84, dailyChange: -0.1),
            logs: completeLogs(days: 14, dailyCalories: 1_500),
            currentTarget: 2_000,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )

        XCTAssertEqual(result.reasonCode, .adherenceGap)
        let suggested = try XCTUnwrap(result.suggestedTarget)
        XCTAssertLessThan(suggested, 2_000, "target follows real TDEE, not the pace error")
        XCTAssertEqual(result.dataSnapshot.adherenceGap7d ?? 0, -500, accuracy: 0.01)
        XCTAssertEqual(result.dataSnapshot.tdeeEstimate ?? 0, 2_270, accuracy: 60)
    }

    func test_weeklyCheckin_partialDays_doNotDepressTDEE() throws {
        // Today (still running, not counted), 10 complete 2000-kcal days and
        // 4 breakfast-only days, stable weight.
        let logs = completeLogs(days: 11, dailyCalories: 2_000)
            + (11..<15).map { daysAgo in
                LogEntry(foodName: "Frühstück", calories: 350, mealType: .breakfast,
                         date: TestDates.dateFor(daysAgo: daysAgo))
            }
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 35, startWeight: 80, dailyChange: 0),
            logs: logs,
            currentTarget: 2_000,
            goalRateKgPerWeek: 0,
            mode: .maintain
        )

        XCTAssertEqual(result.dataSnapshot.completeLogDays14d, 10)
        XCTAssertEqual(result.dataSnapshot.tdeeEstimate ?? 0, 2_000, accuracy: 1)
        XCTAssertEqual(result.suggestedTarget, 2_000)
    }

    func test_weeklyCheckin_tooFewCompleteDays_givesNoSuggestion() {
        // Logged every day (passes the 5-of-7 gate), but besides today only 6 days are complete.
        let logs = completeLogs(days: 7, dailyCalories: 2_000)
            + (7..<15).map { daysAgo in
                LogEntry(foodName: "Snack", calories: 300, mealType: .snack,
                         date: TestDates.dateFor(daysAgo: daysAgo))
            }
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 35, startWeight: 80, dailyChange: 0),
            logs: logs,
            currentTarget: 2_000,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )

        XCTAssertNil(result.suggestedTarget)
        XCTAssertEqual(result.reasonCode, .insufficientLogDays)
        XCTAssertEqual(result.dataSnapshot.completeLogDays14d, 6)
    }

    func test_weeklyCheckin_smoothsTowardPreviousTDEE() throws {
        // Fresh fortnight says TDEE 2000 (stable weight), previous check-in said 2400:
        // one fortnight may move the estimate at most halfway → 2200. The user eats
        // 2000 against an 1800 target, so the target is recalculated (not on-target).
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 35, startWeight: 80, dailyChange: 0),
            logs: completeLogs(days: 14, dailyCalories: 2_000),
            currentTarget: 1_800,
            goalRateKgPerWeek: 0,
            mode: .maintain,
            previousTDEE: 2_400
        )

        XCTAssertEqual(result.dataSnapshot.tdeeEstimate ?? 0, 2_200, accuracy: 1)
        // 35 daily weigh-ins, all days logged and a previous estimate: the data
        // is high-confidence, so the weekly cap is 300 instead of 150.
        XCTAssertEqual(result.suggestedTarget, 2_100, "+400 wanted, capped at the confident +300")
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_weeklyCheckin_onPace_andOnTarget_keepsTarget_despiteStalePrior() throws {
        // Losing exactly the planned 0.5 kg/week while eating the 2200 target:
        // the target is empirically right. A stale previous TDEE (3000) must not
        // talk the card into "+150 kcal" next to "Du bist im Plan".
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 45, startWeight: 85, dailyChange: -0.5 / 7),
            logs: completeLogs(days: 14, dailyCalories: 2_200),
            currentTarget: 2_200,
            goalRateKgPerWeek: -0.5,
            mode: .cut,
            previousTDEE: 3_000
        )

        XCTAssertEqual(result.reasonCode, .trendOnTrack)
        XCTAssertEqual(result.suggestedTarget, 2_200)
        XCTAssertEqual(result.kcalDiff, 0)
        XCTAssertFalse(result.multiWeekConvergence)
    }

    func test_weeklyCheckin_neverSuggestsBelowFloor() throws {
        let result = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: linearWeighings(days: 35, startWeight: 60, dailyChange: 0),
            logs: completeLogs(days: 14, dailyCalories: 1_250),
            currentTarget: 1_250,
            goalRateKgPerWeek: -1.0,
            mode: .cut
        )
        XCTAssertEqual(try XCTUnwrap(result.suggestedTarget), 1_200)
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
    // MARK: Weekly adjustment (target = TDEE + goal)

    func test_adjustment_zero_when_target_already_matches_tdee_and_goal() {
        // TDEE 2750, goal −0.5 kg/wk → 2750 − 550 = 2200 = current target.
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, tdeeEstimate: 2750, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result.newTarget, 2200, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, 0, accuracy: 0.01)
        XCTAssertFalse(result.multiWeekConvergence)
    }

    func test_adjustment_deadband_ignores_changes_under_50kcal() {
        let small = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, tdeeEstimate: 2790, goalRateKgPerWeek: -0.5   // desired 2240 (+40)
        )
        XCTAssertEqual(small.adjustment, 0, accuracy: 0.01)

        let real = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, tdeeEstimate: 2810, goalRateKgPerWeek: -0.5   // desired 2260 (+60)
        )
        XCTAssertEqual(real.newTarget, 2250, accuracy: 0.01)
    }

    func test_adjustment_clamped_at_minus_150() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, tdeeEstimate: 2300, goalRateKgPerWeek: -0.5   // desired 1750
        )
        XCTAssertEqual(result.newTarget, 2050, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, -150, accuracy: 0.01)
        XCTAssertEqual(result.rawAdjustment, -450, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_adjustment_clamped_at_plus_150() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2200, tdeeEstimate: 3200, goalRateKgPerWeek: -0.5   // desired 2650
        )
        XCTAssertEqual(result.newTarget, 2350, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_bulk_target_sits_above_tdee() {
        // TDEE 2600, +0.3 kg/wk → 2600 + 330 = 2930 → capped step from 2800.
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2800, tdeeEstimate: 2600, goalRateKgPerWeek: 0.3
        )
        XCTAssertEqual(result.newTarget, 2925, accuracy: 0.01)
    }

    func test_automatic_target_never_below_floor() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 1250, tdeeEstimate: 1100, goalRateKgPerWeek: -1.0
        )
        XCTAssertEqual(result.newTarget, 1200)
    }

    func test_adjustment_quantized_to_25() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            currentTarget: 2213, tdeeEstimate: 2700, goalRateKgPerWeek: -0.5   // desired 2150
        )
        XCTAssertEqual(result.newTarget, 2150, accuracy: 0.01)
        XCTAssertEqual(result.newTarget.truncatingRemainder(dividingBy: 25), 0, accuracy: 0.01)
    }

    // MARK: TDEE smoothing

    func test_smoothedTDEE_moves_halfway_toward_new_estimate() {
        XCTAssertEqual(AdaptiveAlgorithmService.smoothedTDEE(new: 2800, previous: 2200), 2500, accuracy: 0.01)
        XCTAssertEqual(AdaptiveAlgorithmService.smoothedTDEE(new: 1800, previous: 2200), 2000, accuracy: 0.01)
    }

    func test_smoothedTDEE_first_estimate_used_as_is() {
        XCTAssertEqual(AdaptiveAlgorithmService.smoothedTDEE(new: 2450, previous: nil), 2450)
        XCTAssertEqual(AdaptiveAlgorithmService.smoothedTDEE(new: 2450, previous: 0), 2450)
    }

    // MARK: Complete-day detection

    func test_tdee_ignores_incomplete_days() throws {
        // 10 full days at 2200 + 4 breakfast-only days at 300, stable weight.
        // Counting the partial days would read as ~1657 kcal intake.
        let logs = dayLogs(Array(repeating: 2200, count: 10) + [300, 300, 300, 300])
        let tdee = try XCTUnwrap(AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: 0, referenceTarget: 2200
        ))
        XCTAssertEqual(tdee, 2200, accuracy: 0.5)
    }

    func test_tdee_nil_with_fewer_than_8_complete_days() {
        let logs = dayLogs(Array(repeating: 2200, count: 7) + Array(repeating: 400, count: 7))
        XCTAssertNil(AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: 0, referenceTarget: 2200
        ))
    }

    func test_complete_day_threshold_never_below_half_the_floor() {
        // A broken 300-kcal target must not make 200-kcal snack days "complete".
        let intakes = AdaptiveAlgorithmService.completeDayIntakes(dayLogs([200, 650]), referenceTarget: 300)
        XCTAssertEqual(intakes, [650])
    }

    // MARK: Adherence

    func test_adherenceGap_detects_eating_well_under_target() throws {
        let gap = try XCTUnwrap(AdaptiveAlgorithmService.adherenceGap(
            logs7d: dayLogs(Array(repeating: 1500, count: 7)), currentTarget: 2000
        ))
        XCTAssertEqual(gap, -500, accuracy: 0.01)
        XCTAssertTrue(AdaptiveAlgorithmService.isAdherenceGap(gap, currentTarget: 2000))
    }

    func test_adherenceGap_tolerates_small_deviation() {
        // 150 kcal or 10 %, whichever is larger: 2400 target → 240 kcal tolerance.
        XCTAssertFalse(AdaptiveAlgorithmService.isAdherenceGap(-100, currentTarget: 2000))
        XCTAssertFalse(AdaptiveAlgorithmService.isAdherenceGap(200, currentTarget: 2400))
        XCTAssertTrue(AdaptiveAlgorithmService.isAdherenceGap(260, currentTarget: 2400))
    }

    func test_adherenceGap_nil_with_too_few_complete_days() {
        XCTAssertNil(AdaptiveAlgorithmService.adherenceGap(
            logs7d: dayLogs([1500, 1500]), currentTarget: 2000
        ))
    }

    // MARK: One floor everywhere

    func test_initialTarget_floors_low_or_broken_tdee() {
        XCTAssertEqual(AdaptiveAlgorithmService.initialTarget(tdee: 2750, goalRateKgPerWeek: -0.5), 2200)
        XCTAssertEqual(AdaptiveAlgorithmService.initialTarget(tdee: 0, goalRateKgPerWeek: -0.5), 1200)
        XCTAssertEqual(AdaptiveAlgorithmService.initialTarget(tdee: .nan, goalRateKgPerWeek: -0.5), 1200)
    }

    func test_manual_targets_share_the_1200_floor() {
        XCTAssertEqual(AdaptiveAlgorithmService.flooredManualTarget(800), 1200)
        XCTAssertEqual(AdaptiveAlgorithmService.flooredManualTarget(0), 1200)
        XCTAssertEqual(AdaptiveAlgorithmService.flooredManualTarget(1830), 1830, "manual values keep their exact kcal")
        XCTAssertEqual(AdaptiveAlgorithmService.flooredCalorieTarget(1190), 1200)
        XCTAssertEqual(AdaptiveAlgorithmService.flooredCalorieTarget(2213), 2225)
    }

    private func dayLogs(_ dailyCalories: [Double]) -> [LogEntry] {
        dailyCalories.enumerated().map { index, kcal in
            LogEntry(foodName: "x", calories: kcal, mealType: .lunch,
                     date: TestDates.dateFor(daysAgo: index))
        }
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
