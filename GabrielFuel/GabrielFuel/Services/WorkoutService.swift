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
    /// True when this workout was saved by this app and can therefore be deleted
    /// from within it. Workouts from Apple Watch / other apps are read-only here.
    var isDeletable: Bool = false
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

    /// Sample types the app must be authorized to SHARE (write) in order to save
    /// a manual workout. `saveManualWorkout` writes both an `HKWorkout` AND an
    /// `activeEnergyBurned` quantity sample, so BOTH types must be requested —
    /// missing the energy type makes the energy-sample write throw and the whole
    /// save silently abort.
    static var manualWorkoutShareTypes: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned)
        ]
    }

    /// Request workout + active-energy write permission. Idempotent. Called when
    /// the manual-entry sheet appears so users who onboarded before this type set
    /// existed still get prompted for the missing energy-share permission.
    func requestAuthorizationIfNeeded() async {
        guard isAvailable else { return }
        // Read AND write permissions — write needed for manual entry.
        do {
            try await store.requestAuthorization(
                toShare: Self.manualWorkoutShareTypes,
                read: [HKObjectType.workoutType()]
            )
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

        // Phase 1: select which indices count toward the total. Mapped to plain
        // value intervals so the selection is a pure, unit-testable function
        // (HKWorkout can't be constructed in tests).
        let intervals = sorted.map {
            WorkoutInterval(
                start: $0.startDate.timeIntervalSince1970,
                end: $0.endDate.timeIntervalSince1970,
                duration: $0.duration,
                energy: energy(of: $0)
            )
        }
        let keptIndices = keptIndices(of: intervals)

        // Phase 2: build display tuples in original sort order
        let appBundleId = HKSource.default().bundleIdentifier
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
                kcal: kcal,
                isDeletable: canDelete(
                    workoutSourceBundleId: w.sourceRevision.source.bundleIdentifier,
                    appBundleId: appBundleId
                )
            )
        }

        let total = deduped.filter { $0.isUsedInTotal }.reduce(0.0) { $0 + $1.kcal }
        return DailyWorkoutSummary(totalKcal: total, workouts: deduped)
    }

    /// Whether a workout can be deleted from within this app. HealthKit only lets
    /// an app delete objects it saved itself, so a workout is deletable only when
    /// its source bundle id matches this app's. Workouts from Apple Watch or other
    /// apps must be removed in their own source.
    static func canDelete(workoutSourceBundleId: String?, appBundleId: String) -> Bool {
        guard let workoutSourceBundleId else { return false }
        return workoutSourceBundleId == appBundleId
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

    /// Delete a workout this app saved. Removes the active-energy sample(s)
    /// associated with the workout first — otherwise the burned energy lingers in
    /// Apple Health and keeps skewing TDEE — then deletes the workout itself.
    /// Throws if HealthKit rejects the delete (e.g. the workout isn't ours).
    func deleteWorkout(_ workout: HKWorkout) async throws {
        guard isAvailable else { return }
        let associated = HKQuery.predicateForObjects(from: workout)
        let energyDescriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: associated)],
            sortDescriptors: []
        )
        // Energy cleanup must succeed BEFORE the workout goes away. The old `try?`
        // swallowed failures here and deleted the workout anyway, leaving orphaned
        // energy samples that invisibly skewed TDEE (no workout left to expose them).
        let energySamples = try await energyDescriptor.result(for: store)
        if !energySamples.isEmpty {
            try await store.delete(energySamples)
        }
        try await store.delete(workout)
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

    /// Plain value-type view of a workout's time span + energy, used by the pure
    /// `keptIndices(of:)` dedup so it can be unit-tested without HealthKit.
    struct WorkoutInterval {
        let start: TimeInterval
        let end: TimeInterval
        let duration: TimeInterval
        let energy: Double
    }

    private static func overlapRatio(_ a: WorkoutInterval, _ b: WorkoutInterval) -> Double {
        let start = max(a.start, b.start)
        let end = min(a.end, b.end)
        let intersection = max(0, end - start)
        let shorter = min(a.duration, b.duration)
        guard shorter > 0 else { return 0 }
        return intersection / shorter
    }

    /// Pure overlap-cluster dedup over value intervals. Two workouts are the
    /// "same" when they overlap >50% of the shorter one; within a cluster only
    /// the highest-energy workout's index is kept. Returns the indices whose
    /// energy should count toward the day total.
    ///
    /// With 3+ mutually-overlapping workouts an index can be added to the kept
    /// set in one iteration and later demoted by a higher-energy overlap found
    /// in a subsequent iteration. The trailing `subtract` reconciles that so a
    /// demoted workout's energy isn't double-counted. Each cluster's
    /// highest-energy workout is never demoted, so every cluster keeps exactly
    /// one entry.
    static func keptIndices(of items: [WorkoutInterval]) -> Set<Int> {
        var kept = Set<Int>()
        var dup = Set<Int>()
        for i in 0..<items.count {
            if dup.contains(i) { continue }
            var bestIndex = i
            var bestEnergy = items[i].energy
            for j in (i + 1)..<items.count {
                if dup.contains(j) { continue }
                if overlapRatio(items[i], items[j]) > 0.5 {
                    if items[j].energy > bestEnergy {
                        dup.insert(bestIndex)
                        bestIndex = j
                        bestEnergy = items[j].energy
                    } else {
                        dup.insert(j)
                    }
                }
            }
            kept.insert(bestIndex)
        }
        kept.subtract(dup)
        return kept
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
