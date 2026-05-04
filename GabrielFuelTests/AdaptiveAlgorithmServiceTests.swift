import XCTest
@testable import GabrielFuel

final class AdaptiveAlgorithmServiceTests: XCTestCase {
    // MARK: TDEE estimation (Tier 1)

    func test_tdee_tier1_simple_no_weight_change() {
        // User logs 2200 kcal/day for 14 days, no weight change → TDEE = 2200
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let trend14dAgo = 80.0
        let trendToday = 80.0
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: trendToday - trend14dAgo
        )
        XCTAssertEqual(tdee, 2200, accuracy: 1)
    }

    func test_tdee_tier1_500g_loss_in_14d_at_2200kcal() {
        // 14d × 2200 logged, lost 0.5 kg → TDEE = 2200 + (0.5 * 7700)/14 = 2475
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: -0.5
        )
        XCTAssertEqual(tdee, 2475, accuracy: 1)
    }

    func test_tdee_tier1_returns_nil_with_too_few_logs() {
        let logs: [LogEntry] = []
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(logs14d: logs, trendChange14d: 0)
        XCTAssertNil(tdee)
    }
}

enum TestDates {
    static func dateFor(daysAgo: Int) -> Date {
        Calendar.current.startOfDay(for: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)))
    }
}

extension AdaptiveAlgorithmServiceTests {
    // MARK: TDEE Tier 2 (Apple Watch)

    func test_tdee_tier2_sums_basal_and_active() {
        // 14d × 1700 basal + 14d × 500 active → mean = 2200
        let basal = Array(repeating: 1700.0, count: 14)
        let active = Array(repeating: 500.0, count: 14)
        let tdee = AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active)
        XCTAssertEqual(tdee, 2200, accuracy: 0.01)
    }

    func test_tdee_tier2_returns_nil_with_fewer_than_14d() {
        let basal = Array(repeating: 1700.0, count: 13)
        let active = Array(repeating: 500.0, count: 13)
        let tdee = AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active)
        XCTAssertNil(tdee)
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
            tdeeEstimate: 2750, currentTarget: 2200, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result.newTarget, 2200, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, 0, accuracy: 0.01)
        XCTAssertFalse(result.multiWeekConvergence)
    }

    func test_adjustment_clamped_at_minus_150() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 2475, currentTarget: 2200, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result.newTarget, 2050, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, -150, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_adjustment_clamped_at_plus_150() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 3000, currentTarget: 2200, goalRateKgPerWeek: 0.5
        )
        XCTAssertEqual(result.newTarget, 2350, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_adjustment_quantized_to_25() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 2520, currentTarget: 2200, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result.newTarget.truncatingRemainder(dividingBy: 25), 0, accuracy: 0.01)
    }

    func test_adjustment_quantization_rounds_correctly() {
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 2530, currentTarget: 2213, goalRateKgPerWeek: -0.5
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
