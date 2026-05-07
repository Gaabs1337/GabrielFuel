import Foundation
import HealthKit

/// Domain types for representing today's workouts after smart deduplication.
struct DedupedWorkout: Identifiable {
    let id = UUID()
    let workout: HKWorkout
    /// True when this workout's energy is included in the day's total.
    /// False when it was identified as a duplicate (overlap >50% with a higher-energy one).
    let isUsedInTotal: Bool
    /// Display name like "Outdoor Run (Strava)".
    let displayName: String
    /// Human-readable activity name like "Outdoor Run".
    let activityName: String
    /// Source app name like "Strava" or "Apple Watch".
    let sourceName: String
    /// Duration in minutes.
    let durationMinutes: Int
    /// Calories from this workout in kcal.
    let kcal: Double
}

struct DailyWorkoutSummary {
    let totalKcal: Double
    let workouts: [DedupedWorkout]
    var duplicateCount: Int { workouts.filter { !$0.isUsedInTotal }.count }
    var keptCount: Int { workouts.filter { $0.isUsedInTotal }.count }
}

/// Fetches HKWorkout objects, applies overlap-merge dedup, and returns a summary
/// for UI display. Pure-functional in spirit — only HealthKit reads, no storage.
class WorkoutService: ObservableObject {
    private let store = HKHealthStore()
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Request workout-type read permission. Idempotent.
    func requestAuthorizationIfNeeded() async {
        guard isAvailable else { return }
        let workoutType = HKObjectType.workoutType()
        // Read AND write permissions — write needed for manual entry.
        do {
            try await store.requestAuthorization(toShare: [workoutType], read: [workoutType])
        } catch {
            // Permission denied — graceful degradation
        }
    }

    /// Returns today's deduped workout summary. Empty when HealthKit unavailable or no workouts.
    func dailyWorkoutSummary(for date: Date) async -> DailyWorkoutSummary {
        guard isAvailable else { return DailyWorkoutSummary(totalKcal: 0, workouts: []) }

        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return DailyWorkoutSummary(totalKcal: 0, workouts: [])
        }

        let predicate = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )

        do {
            let workouts = try await descriptor.result(for: store)
            return Self.dedupe(workouts: workouts)
        } catch {
            return DailyWorkoutSummary(totalKcal: 0, workouts: [])
        }
    }

    /// Pure overlap-merge dedup. Exposed as static for unit-testability (tests can be added later).
    static func dedupe(workouts: [HKWorkout]) -> DailyWorkoutSummary {
        guard !workouts.isEmpty else { return DailyWorkoutSummary(totalKcal: 0, workouts: []) }

        // Sort by start time
        let sorted = workouts.sorted { $0.startDate < $1.startDate }

        // Phase 1: identify duplicate pairs. For each workout, check if any earlier workout
        // (already kept) overlaps >50%. If yes, the higher-energy of the two stays.
        var keptIndices = Set<Int>()
        var duplicateIndices = Set<Int>()

        for i in 0..<sorted.count {
            if duplicateIndices.contains(i) { continue }

            var bestIndex = i
            var bestEnergy = energy(of: sorted[i])

            for j in (i + 1)..<sorted.count {
                if duplicateIndices.contains(j) { continue }
                if overlapRatio(sorted[i], sorted[j]) > 0.5 {
                    let jEnergy = energy(of: sorted[j])
                    if jEnergy > bestEnergy {
                        // j wins: previous best becomes duplicate
                        duplicateIndices.insert(bestIndex)
                        bestIndex = j
                        bestEnergy = jEnergy
                    } else {
                        duplicateIndices.insert(j)
                    }
                }
            }
            keptIndices.insert(bestIndex)
        }

        // Phase 2: build display tuples in original sort order
        let deduped = sorted.enumerated().map { (idx, w) -> DedupedWorkout in
            let kcal = energy(of: w)
            let activity = activityName(for: w.workoutActivityType)
            let source = w.sourceRevision.source.name
            return DedupedWorkout(
                workout: w,
                isUsedInTotal: keptIndices.contains(idx),
                displayName: "\(activity) (\(source))",
                activityName: activity,
                sourceName: source,
                durationMinutes: Int(w.duration / 60),
                kcal: kcal
            )
        }

        let total = deduped.filter { $0.isUsedInTotal }.reduce(0.0) { $0 + $1.kcal }
        return DailyWorkoutSummary(totalKcal: total, workouts: deduped)
    }

    /// Save a manually-logged workout to HealthKit. Returns the saved UUID.
    /// Caller should NOT additionally insert anything in SwiftData — HKWorkout is the source of truth.
    func saveManualWorkout(
        activityType: HKWorkoutActivityType,
        start: Date,
        durationMinutes: Int,
        kcal: Double
    ) async throws {
        guard isAvailable else { return }
        let end = Calendar.current.date(byAdding: .minute, value: durationMinutes, to: start) ?? start

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activityType

        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: nil)
        try await builder.beginCollection(at: start)

        let energySample = HKQuantitySample(
            type: HKQuantityType(.activeEnergyBurned),
            quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
            start: start, end: end
        )
        try await builder.addSamples([energySample])

        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }

    /// Returns true if any existing workout on `date` overlaps the proposed manual entry by >50%.
    /// Used as conflict warning before saving manual workouts.
    func hasOverlappingWorkout(start: Date, durationMinutes: Int) async -> Bool {
        guard isAvailable else { return false }
        let proposedEnd = Calendar.current.date(byAdding: .minute, value: durationMinutes, to: start) ?? start
        let dayStart = Calendar.current.startOfDay(for: start)
        guard let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) else { return false }

        let predicate = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )

        do {
            let existing = try await descriptor.result(for: store)
            return existing.contains { existing in
                let intersection = max(0, min(existing.endDate.timeIntervalSince1970, proposedEnd.timeIntervalSince1970)
                                          - max(existing.startDate.timeIntervalSince1970, start.timeIntervalSince1970))
                let proposedDuration = TimeInterval(durationMinutes * 60)
                let shorterDuration = min(existing.duration, proposedDuration)
                guard shorterDuration > 0 else { return false }
                return intersection / shorterDuration > 0.5
            }
        } catch {
            return false
        }
    }

    // MARK: Helpers

    private static func energy(of workout: HKWorkout) -> Double {
        let kcalUnit = HKUnit.kilocalorie()
        let stat = workout.statistics(for: HKQuantityType(.activeEnergyBurned))
        return stat?.sumQuantity()?.doubleValue(for: kcalUnit) ?? 0
    }

    private static func overlapRatio(_ a: HKWorkout, _ b: HKWorkout) -> Double {
        let start = max(a.startDate.timeIntervalSince1970, b.startDate.timeIntervalSince1970)
        let end = min(a.endDate.timeIntervalSince1970, b.endDate.timeIntervalSince1970)
        let intersection = max(0, end - start)
        let shorter = min(a.duration, b.duration)
        guard shorter > 0 else { return 0 }
        return intersection / shorter
    }

    private static func activityName(for type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "Laufen"
        case .walking: return "Gehen"
        case .cycling: return "Radfahren"
        case .swimming: return "Schwimmen"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Krafttraining"
        case .yoga: return "Yoga"
        case .highIntensityIntervalTraining: return "HIIT"
        case .hiking: return "Wandern"
        case .rowing: return "Rudern"
        case .elliptical: return "Crosstrainer"
        case .stairClimbing, .stairs: return "Treppen"
        case .dance: return "Tanzen"
        case .pilates: return "Pilates"
        case .crossTraining: return "Cross-Training"
        case .other: return "Workout"
        default: return "Workout"
        }
    }

    /// All activity types we expose in the manual-entry picker.
    static var manualEntryTypes: [(HKWorkoutActivityType, String, Double)] {
        // (activityType, displayName, default kcal/min for 75kg person)
        // MET-based: kcal/min = MET × 75 × 0.0175
        return [
            (.walking, "Gehen", 4.5 * 75 * 0.0175),       // 5.9
            (.running, "Laufen", 9.5 * 75 * 0.0175),      // 12.5
            (.cycling, "Radfahren", 7.5 * 75 * 0.0175),   // 9.8
            (.traditionalStrengthTraining, "Krafttraining", 5.5 * 75 * 0.0175), // 7.2
            (.yoga, "Yoga", 2.5 * 75 * 0.0175),           // 3.3
            (.highIntensityIntervalTraining, "HIIT", 8.0 * 75 * 0.0175), // 10.5
            (.swimming, "Schwimmen", 7.0 * 75 * 0.0175),  // 9.2
            (.hiking, "Wandern", 6.0 * 75 * 0.0175),      // 7.9
            (.rowing, "Rudern", 7.0 * 75 * 0.0175),       // 9.2
            (.dance, "Tanzen", 5.0 * 75 * 0.0175),        // 6.6
            (.pilates, "Pilates", 3.5 * 75 * 0.0175),     // 4.6
            (.other, "Anderes Workout", 5.0 * 75 * 0.0175) // 6.6 default
        ]
    }
}
