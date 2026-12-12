import Foundation
import HealthKit
import WidgetKit

/// Wraps all HealthKit read/write operations. Gracefully degrades when HealthKit is
/// unavailable (older devices) or permission is denied — the app never crashes or blocks.
///
/// **Write types:** dietaryEnergyConsumed, dietaryProtein, dietaryCarbohydrates,
/// dietaryFatTotal, bodyMass, workoutType, activeEnergyBurned (manual workout energy).
/// **Read types:** bodyMass (weight import), stepCount, activeEnergyBurned.
class HealthKitService: ObservableObject {
    private let store = HKHealthStore()
    /// False on devices where HealthKit is not supported (e.g. iPad without entitlement).
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    @Published var lastSyncDate: Date?
    @Published var authorizationStatus: HKAuthorizationStatus = .notDetermined

    private var writeTypes: Set<HKSampleType> {
        [
            HKQuantityType(.bodyMass),
            HKQuantityType(.dietaryEnergyConsumed),
            HKQuantityType(.dietaryProtein),
            HKQuantityType(.dietaryCarbohydrates),
            HKQuantityType(.dietaryFatTotal),
            HKObjectType.workoutType(),          // Wave C: manual workout entry
            HKQuantityType(.activeEnergyBurned)  // manual workout energy sample — required or the save throws
        ]
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKQuantityType(.bodyMass),
            HKQuantityType(.stepCount),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.basalEnergyBurned),  // Phase 2 Tier 2 TDEE
            HKObjectType.workoutType()           // Wave C: workout dedup
        ]
    }

    /// Presents the system HealthKit permission dialog. Must be called on first toggle in Settings.
    /// Note: this does NOT throw when the user denies — denial only shows up in the
    /// share-authorization status afterwards, so callers must check `dietaryWriteDenied`.
    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
        await MainActor.run { refreshAuthorizationStatus() }
    }

    /// Re-reads the share status of the dietary-energy type into `authorizationStatus`.
    /// That type is the proxy for "can this app write to Health" — HealthKit hides
    /// read-authorization by design, so only write status is surfaced in the UI.
    @MainActor
    func refreshAuthorizationStatus() {
        guard isAvailable else { return }
        authorizationStatus = store.authorizationStatus(for: HKQuantityType(.dietaryEnergyConsumed))
    }

    /// True when the user explicitly denied write access for dietary energy.
    var dietaryWriteDenied: Bool {
        isAvailable && store.authorizationStatus(for: HKQuantityType(.dietaryEnergyConsumed)) == .sharingDenied
    }

    /// Timestamp for HK dietary samples. `LogEntry.date` is normalised to midnight,
    /// which put every meal at 00:00 in Apple Health. Same-day logs use the actual
    /// log time; backdated logs use noon of that day as a neutral default.
    static func sampleDate(forDay day: Date, loggedAt: Date = Date()) -> Date {
        let cal = Calendar.current
        if cal.isDate(day, inSameDayAs: loggedAt) { return loggedAt }
        return cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    /// Writes calories + macros for one log entry. Returns true only when every write
    /// succeeded — callers gate `healthKitLastSync` on this so Settings can't claim a
    /// sync that never reached Health (denied write permission, transient HK errors).
    func mirrorDietary(
        calories: Double, protein: Double?, carbs: Double?, fat: Double?,
        date: Date, externalId: UUID
    ) async -> Bool {
        guard isAvailable else { return false }
        do {
            if calories > 0 {
                try await writeCalories(calories, date: date, externalId: externalId)
            }
            if protein != nil || carbs != nil || fat != nil {
                try await writeMacros(protein: protein, carbs: carbs, fat: fat, date: date, externalId: externalId)
            }
            return true
        } catch {
            return false
        }
    }

    /// Weight counterpart of `mirrorDietary` — success-gated so lastSync stays honest.
    func mirrorWeight(_ kg: Double, date: Date, externalId: UUID) async -> Bool {
        guard isAvailable else { return false }
        do {
            try await writeWeight(kg, date: date, externalId: externalId)
            return true
        } catch {
            return false
        }
    }

    func writeCalories(_ kcal: Double, date: Date, externalId: UUID? = nil) async throws {
        guard isAvailable else { return }
        let type = HKQuantityType(.dietaryEnergyConsumed)
        let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: kcal)
        var metadata: [String: Any]? = nil
        if let externalId {
            metadata = [HKMetadataKeyExternalUUID: externalId.uuidString]
        }
        let sample = HKQuantitySample(
            type: type, quantity: quantity, start: date, end: date, metadata: metadata
        )
        try await store.save(sample)
    }

    func writeWeight(_ kg: Double, date: Date, externalId: UUID? = nil) async throws {
        guard isAvailable else { return }
        let type = HKQuantityType(.bodyMass)
        let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg)
        // Tag with external UUID for traceability — lets us link back to our own
        // WeightEntry record on subsequent reads if needed.
        var metadata: [String: Any]? = nil
        if let externalId {
            metadata = [HKMetadataKeyExternalUUID: externalId.uuidString]
        }
        let sample = HKQuantitySample(
            type: type, quantity: quantity, start: date, end: date, metadata: metadata
        )
        try await store.save(sample)
    }

    /// Writes all three macros in a single batch save.
    func writeMacros(protein: Double?, carbs: Double?, fat: Double?, date: Date, externalId: UUID? = nil) async throws {
        guard isAvailable else { return }
        var samples: [HKQuantitySample] = []
        var metadata: [String: Any]? = nil
        if let externalId {
            metadata = [HKMetadataKeyExternalUUID: externalId.uuidString]
        }
        if let p = protein {
            let s = HKQuantitySample(
                type: HKQuantityType(.dietaryProtein),
                quantity: HKQuantity(unit: .gram(), doubleValue: p),
                start: date, end: date, metadata: metadata
            )
            samples.append(s)
        }
        if let c = carbs {
            let s = HKQuantitySample(
                type: HKQuantityType(.dietaryCarbohydrates),
                quantity: HKQuantity(unit: .gram(), doubleValue: c),
                start: date, end: date, metadata: metadata
            )
            samples.append(s)
        }
        if let f = fat {
            let s = HKQuantitySample(
                type: HKQuantityType(.dietaryFatTotal),
                quantity: HKQuantity(unit: .gram(), doubleValue: f),
                start: date, end: date, metadata: metadata
            )
            samples.append(s)
        }
        if !samples.isEmpty {
            try await store.save(samples)
        }
    }

    /// Deletes all dietary samples (calories + macros) tagged with the given LogEntry UUID.
    /// Silent on failure — HK denial or missing samples are non-fatal.
    func deleteLogEntrySamples(externalId: UUID) async {
        guard isAvailable else { return }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeyExternalUUID,
            allowedValues: [externalId.uuidString]
        )
        let types: [HKQuantityType] = [
            HKQuantityType(.dietaryEnergyConsumed),
            HKQuantityType(.dietaryProtein),
            HKQuantityType(.dietaryCarbohydrates),
            HKQuantityType(.dietaryFatTotal),
        ]
        for type in types {
            _ = try? await store.deleteObjects(of: type, predicate: predicate)
        }
    }

    /// Deletes EVERY sample this app ever wrote (dietary energy/macros + bodyMass).
    /// Backs "Alle Daten löschen": once the LogEntry/WeightEntry rows are gone their
    /// UUIDs are unrecoverable, so per-entry deletion is impossible afterwards and
    /// Health would keep phantom meals forever. HK only lets an app delete its own
    /// writes, so this can't touch other sources. Best-effort, silent on failure.
    func deleteAllAppSamples() async {
        guard isAvailable else { return }
        let predicate = HKQuery.predicateForObjects(from: HKSource.default())
        let types: [HKSampleType] = [
            HKQuantityType(.dietaryEnergyConsumed),
            HKQuantityType(.dietaryProtein),
            HKQuantityType(.dietaryCarbohydrates),
            HKQuantityType(.dietaryFatTotal),
            HKQuantityType(.bodyMass),
            HKQuantityType(.activeEnergyBurned),
            HKObjectType.workoutType(),
        ]
        for type in types {
            _ = try? await store.deleteObjects(of: type, predicate: predicate)
        }
    }

    /// Deletes bodyMass samples this app wrote that carry the given WeightEntry UUID.
    /// Called when the user deletes a weight entry in-app so synced measurements don't
    /// orphan in Apple Health. Best-effort: HK can only delete its own writes, so
    /// entries imported from other apps (no matching external UUID) are silent no-ops.
    func deleteWeightSamples(externalId: UUID) async {
        guard isAvailable else { return }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeyExternalUUID,
            allowedValues: [externalId.uuidString]
        )
        _ = try? await store.deleteObjects(of: HKQuantityType(.bodyMass), predicate: predicate)
    }

    /// Fetches body mass samples from the last `days` days. Filters out samples written
    /// by GabrielFuel itself — otherwise our own writes round-trip back as duplicates.
    /// Used at app start to pre-populate the weight chart with data entered in OTHER apps
    /// (Apple Health manual entry, Withings, smart scales, etc.).
    func fetchRecentWeights(days: Int = 7) async -> [HealthWeightSample] {
        guard isAvailable else { return [] }
        let type = HKQuantityType(.bodyMass)
        let cal = Calendar.current
        let startDate = cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: Date())) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: Date())
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        do {
            let results = try await descriptor.result(for: store)
            // Get our own bundle ID once so we can identify our own samples
            let ownBundleId = Bundle.main.bundleIdentifier
            return results
                .filter { sample in
                    // Reject samples we wrote ourselves to prevent duplicate import
                    sample.sourceRevision.source.bundleIdentifier != ownBundleId
                }
                .map { sample in
                    HealthWeightSample(
                        weight: sample.quantity.doubleValue(for: .gramUnit(with: .kilo)),
                        date: sample.startDate
                    )
                }
        } catch {
            return []
        }
    }
}

extension HealthKitService {
    /// Returns daily-summed values of `quantityType` for the last `days` days.
    /// Days with no samples produce a 0 entry. Returns empty when HealthKit is unavailable
    /// or query fails — caller falls back to a lower TDEE tier.
    func dailySums(of quantityType: HKQuantityTypeIdentifier, days: Int, unit: HKUnit) async -> [Double] {
        guard isAvailable else { return [] }
        let type = HKQuantityType(quantityType)
        let calendar = Calendar.current
        let endDate = calendar.startOfDay(for: Date())
        guard let startDate = calendar.date(byAdding: .day, value: -days, to: endDate) else { return [] }

        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate)
        // A statistics collection with .cumulativeSum lets HealthKit merge
        // overlapping sources. Summing raw samples counted iPhone AND Watch steps /
        // active energy for the same minutes, inflating the step tier and Tier-2 TDEE.
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: startDate,
            intervalComponents: DateComponents(day: 1)
        )
        do {
            let collection = try await descriptor.result(for: store)
            var perDay: [Date: Double] = [:]
            collection.enumerateStatistics(from: startDate, to: endDate) { statistics, _ in
                if let sum = statistics.sumQuantity() {
                    perDay[calendar.startOfDay(for: statistics.startDate)] = sum.doubleValue(for: unit)
                }
            }
            return Self.denseDailyValues(perDay, from: startDate, days: days, calendar: calendar)
        } catch {
            return []
        }
    }

    /// One value per calendar day starting at `startDate`, 0 for days without data.
    static func denseDailyValues(
        _ perDay: [Date: Double],
        from startDate: Date,
        days: Int,
        calendar: Calendar = .current
    ) -> [Double] {
        (0..<max(0, days)).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: startDate) ?? startDate
            return perDay[calendar.startOfDay(for: date)] ?? 0
        }
    }

    /// Convenience: 14-day basal energy in kcal/day.
    func basalEnergy14d() async -> [Double] {
        await dailySums(of: .basalEnergyBurned, days: 14, unit: .kilocalorie())
    }

    /// Convenience: 14-day active energy in kcal/day.
    func activeEnergy14d() async -> [Double] {
        await dailySums(of: .activeEnergyBurned, days: 14, unit: .kilocalorie())
    }

    /// Median of last 14 days of step counts. Returns 0 when no data.
    func medianSteps14d() async -> Int {
        // Drop the zero-padded no-data days `dailySums` emits for days without
        // step samples. Counting those as genuine 0-step days drags the median
        // toward 0 and mis-tiers the activity multiplier (→ too-low TDEE) for any
        // user who didn't carry their phone every day of the window.
        let arr = await dailySums(of: .stepCount, days: 14, unit: .count()).filter { $0 > 0 }
        guard !arr.isEmpty else { return 0 }
        let sorted = arr.sorted()
        return Int(sorted[sorted.count / 2])
    }
}

/// Keeps the small steps widget current without giving the extension direct
/// access to HealthKit. The app owns Health authorization and publishes only
/// today's aggregate into its existing shared App Group.
final class StepWidgetSync {
    static let shared = StepWidgetSync()

    private let store = HKHealthStore()
    private let stepType = HKQuantityType(.stepCount)
    private let lock = NSLock()
    private var observer: HKObserverQuery?
    private let appGroup = AppGroupConfig.identifier
    private let snapshotKey = AppGroupConfig.stepsSnapshotKey
    private let enabledKey = AppGroupConfig.stepsEnabledKey

    private init() {}

    func start() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        UserDefaults(suiteName: appGroup)?.set(true, forKey: enabledKey)
        let queryToExecute: HKObserverQuery? = lock.withLock {
            guard observer == nil else { return nil }
            let query = HKObserverQuery(sampleType: stepType, predicate: nil) { [weak self] _, completion, _ in
                guard let self else { completion(); return }
                self.refresh { completion() }
            }
            observer = query
            return query
        }
        if let queryToExecute {
            store.execute(queryToExecute)
            // Step-count background delivery is capped by iOS (at most hourly).
            store.enableBackgroundDelivery(for: stepType, frequency: .hourly) { _, _ in }
        }
        refresh()
    }

    func stop() {
        UserDefaults(suiteName: appGroup)?.set(false, forKey: enabledKey)
        let existing: HKObserverQuery? = lock.withLock {
            let current = observer
            observer = nil
            return current
        }
        if let existing {
            store.stop(existing)
        }
        store.disableBackgroundDelivery(for: stepType) { _, _ in }
        UserDefaults(suiteName: appGroup)?.removeObject(forKey: snapshotKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "GabrielFuelStepsWidget")
    }

    func refresh(completion: @escaping () -> Void = {}) {
        guard HKHealthStore.isHealthDataAvailable() else { completion(); return }
        let now = Date()
        let dayStart = Calendar.current.startOfDay(for: now)
        let predicate = HKQuery.predicateForSamples(withStart: dayStart, end: now)
        let query = HKStatisticsQuery(
            quantityType: stepType,
            quantitySamplePredicate: predicate,
            options: .cumulativeSum
        ) { [weak self] _, statistics, error in
            defer { completion() }
            guard let self, error == nil else { return }
            // A query begun before midnight must never publish yesterday's count.
            guard Calendar.current.isDate(dayStart, inSameDayAs: Date()) else { return }
            let count = max(0, Int((statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0).rounded()))
            guard let defaults = UserDefaults(suiteName: self.appGroup),
                  defaults.bool(forKey: self.enabledKey) else { return }
            let dayStartEpoch = dayStart.timeIntervalSince1970
            if let existingData = defaults.data(forKey: self.snapshotKey),
               let existing = try? JSONDecoder().decode(StepsWidgetSnapshot.self, from: existingData),
               existing.dayStart == dayStartEpoch && existing.count == count {
                // Unchanged step count: skip WidgetKit reload to preserve daily budget.
                return
            }
            let snapshot = StepsWidgetSnapshot(dayStart: dayStartEpoch,
                                               count: count, updatedAt: Date().timeIntervalSince1970)
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            defaults.set(data, forKey: self.snapshotKey)
            WidgetCenter.shared.reloadTimelines(ofKind: "GabrielFuelStepsWidget")
        }
        store.execute(query)
    }
}
// `StepsWidgetSnapshot` lives in `SharedContracts.swift` (shared with widget extension).
