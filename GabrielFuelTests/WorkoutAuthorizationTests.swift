import XCTest
import HealthKit
@testable import GabrielFuel

/// Regression guard for the manual-workout save path.
///
/// `WorkoutService.saveManualWorkout` writes BOTH an `HKWorkout` and an
/// `activeEnergyBurned` quantity sample to HealthKit. Saving a sample requires
/// SHARE (write) authorization for that exact sample type. The original bug:
/// only `workoutType` was ever requested, so writing the energy sample threw an
/// authorization error and the entire save silently aborted — the beta tester
/// could "add" a workout but it never persisted.
final class WorkoutAuthorizationTests: XCTestCase {

    func test_manualWorkoutShareTypes_includesWorkoutType() {
        XCTAssertTrue(
            WorkoutService.manualWorkoutShareTypes.contains(HKObjectType.workoutType()),
            "Saving an HKWorkout needs workout-type share authorization."
        )
    }

    func test_manualWorkoutShareTypes_includesActiveEnergy() {
        XCTAssertTrue(
            WorkoutService.manualWorkoutShareTypes.contains(HKQuantityType(.activeEnergyBurned)),
            "saveManualWorkout writes an activeEnergyBurned sample, so its share authorization is required — otherwise the save throws and the workout is never persisted."
        )
    }

    // MARK: Deletion ownership

    func test_canDelete_trueForOwnApp() {
        XCTAssertTrue(WorkoutService.canDelete(
            workoutSourceBundleId: "com.gabrielfuel.app",
            appBundleId: "com.gabrielfuel.app"
        ))
    }

    func test_canDelete_falseForOtherSource() {
        XCTAssertFalse(WorkoutService.canDelete(
            workoutSourceBundleId: "com.apple.health",
            appBundleId: "com.gabrielfuel.app"
        ), "Workouts from Apple Watch / other apps cannot be deleted by this app.")
    }

    func test_canDelete_falseWhenSourceUnknown() {
        XCTAssertFalse(WorkoutService.canDelete(
            workoutSourceBundleId: nil,
            appBundleId: "com.gabrielfuel.app"
        ))
    }
}
