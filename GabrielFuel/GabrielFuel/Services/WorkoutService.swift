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

struct PeriodWorkoutSummary: Equatable {
    let totalKcal: Double
    let workoutCount: Int
    let activeDays: Int
}

/// Fetches HKWorkout objects, applies overlap-merge dedup, and returns a summary
/// for UI display. Pure-functional in spirit — only HealthKit reads, no storage.
class WorkoutService: ObservableObject {
    private struct PeriodKey: Hashable {
        let start: Date
        let end: Date
    }

    private let store = HKHealthStore()
    private let cacheLock = NSLock()
    private var summaryCache: [Date: (createdAt: Date, summary: DailyWorkoutSummary)] = [:]
    private var periodSummaryCache: [PeriodKey: (createdAt: Date, summary: PeriodWorkoutSummary)] = [:]
    private let cacheLifetime: TimeInterval = 5 * 60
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
        if let cached = cachedSummary(for: dayStart) { return cached }

        // Do not start an HK sample query before iOS has completed the workout
        // authorization flow. On fresh installs/simulators that query could keep
        // the app's event loop busy for ~30 seconds and made tab changes feel stuck.
        guard await workoutReadRequestIsResolved() else {
            return DailyWorkoutSummary(totalKcal: 0, workouts: [])
        }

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
            let summary = Self.dedupe(workouts: workouts)
            storeCachedSummary(summary, for: dayStart)
            return summary
        } catch {
            return DailyWorkoutSummary(totalKcal: 0, workouts: [])
        }
    }

    /// One HealthKit query for a whole review window. This avoids seven serial
    /// day queries when the statistics screen opens and applies the same overlap
    /// deduplication as the Home workout card.
    func workoutSummary(from startDate: Date, through endDate: Date) async -> PeriodWorkoutSummary {
        let empty = PeriodWorkoutSummary(totalKcal: 0, workoutCount: 0, activeDays: 0)
        guard isAvailable else { return empty }

        let calendar = Calendar.current
        let start = calendar.startOfDay(for: min(startDate, endDate))
        let finalDay = calendar.startOfDay(for: max(startDate, endDate))
        guard let endExclusive = calendar.date(byAdding: .day, value: 1, to: finalDay) else {
            return empty
        }
        let key = PeriodKey(start: start, end: endExclusive)
        if let cached = cachedPeriodSummary(for: key) { return cached }
        guard await workoutReadRequestIsResolved() else { return empty }

        let predicate = HKQuery.predicateForSamples(withStart: start, end: endExclusive)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        do {
            let workouts = try await descriptor.result(for: store)
            let deduped = Self.dedupe(workouts: workouts)
            let included = deduped.workouts.filter(\.isUsedInTotal)
            let summary = PeriodWorkoutSummary(
                totalKcal: deduped.totalKcal,
                workoutCount: included.count,
                activeDays: Set(included.map { calendar.startOfDay(for: $0.workout.startDate) }).count
            )
            storeCachedPeriodSummary(summary, for: key)
            return summary
        } catch {
            return empty
        }
    }

    private func workoutReadRequestIsResolved() async -> Bool {
        await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(
                // The home card only reads workouts. Keep this check independent
                // from the optional manual-workout write permission; otherwise a
                // user who deliberately skipped writing would never see workouts
                // they already allowed GabrielFuel to read.
                toShare: [],
                read: [HKObjectType.workoutType()]
            ) { status, error in
                continuation.resume(returning: error == nil && status != .shouldRequest)
            }
        }
    }

    private func cachedSummary(for dayStart: Date) -> DailyWorkoutSummary? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let cached = summaryCache[dayStart],
              Date().timeIntervalSince(cached.createdAt) < cacheLifetime else {
            summaryCache[dayStart] = nil
            return nil
        }
        return cached.summary
    }

    private func storeCachedSummary(_ summary: DailyWorkoutSummary, for dayStart: Date) {
        cacheLock.lock()
        summaryCache[dayStart] = (Date(), summary)
        cacheLock.unlock()
    }

    private func cachedPeriodSummary(for key: PeriodKey) -> PeriodWorkoutSummary? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let cached = periodSummaryCache[key],
              Date().timeIntervalSince(cached.createdAt) < cacheLifetime else {
            periodSummaryCache[key] = nil
            return nil
        }
        return cached.summary
    }

    private func storeCachedPeriodSummary(_ summary: PeriodWorkoutSummary, for key: PeriodKey) {
        cacheLock.lock()
        periodSummaryCache[key] = (Date(), summary)
        cacheLock.unlock()
    }

    private func invalidateSummaryCache() {
        cacheLock.lock()
        summaryCache.removeAll()
        periodSummaryCache.removeAll()
        cacheLock.unlock()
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
        invalidateSummaryCache()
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
        invalidateSummaryCache()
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
        case .cardioDance, .socialDance: return "Tanzen"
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
            (.cardioDance, "Tanzen", 5.0 * 75 * 0.0175),  // 6.6
            (.pilates, "Pilates", 3.5 * 75 * 0.0175),     // 4.6
            (.other, "Anderes Workout", 5.0 * 75 * 0.0175) // 6.6 default
        ]
    }
}
