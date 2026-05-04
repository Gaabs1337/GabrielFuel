import Foundation
import HealthKit

/// Wraps all HealthKit read/write operations. Gracefully degrades when HealthKit is
/// unavailable (older devices) or permission is denied — the app never crashes or blocks.
///
/// **Write types:** dietaryEnergyConsumed, dietaryProtein, dietaryCarbohydrates,
/// dietaryFatTotal, bodyMass.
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
            HKQuantityType(.dietaryFatTotal)
        ]
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKQuantityType(.bodyMass),
            HKQuantityType(.stepCount),
            HKQuantityType(.activeEnergyBurned)
        ]
    }

    /// Presents the system HealthKit permission dialog. Must be called on first toggle in Settings.
    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
    }

    func writeCalories(_ kcal: Double, date: Date) async throws {
        guard isAvailable else { return }
        let type = HKQuantityType(.dietaryEnergyConsumed)
        let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: kcal)
        let sample = HKQuantitySample(type: type, quantity: quantity, start: date, end: date)
        try await store.save(sample)
    }

    func writeWeight(_ kg: Double, date: Date) async throws {
        guard isAvailable else { return }
        let type = HKQuantityType(.bodyMass)
        let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg)
        let sample = HKQuantitySample(type: type, quantity: quantity, start: date, end: date)
        try await store.save(sample)
    }

    /// Writes all three macros in a single batch save.
    func writeMacros(protein: Double?, carbs: Double?, fat: Double?, date: Date) async throws {
        guard isAvailable else { return }
        var samples: [HKQuantitySample] = []
        if let p = protein {
            let s = HKQuantitySample(
                type: HKQuantityType(.dietaryProtein),
                quantity: HKQuantity(unit: .gram(), doubleValue: p),
                start: date, end: date
            )
            samples.append(s)
        }
        if let c = carbs {
            let s = HKQuantitySample(
                type: HKQuantityType(.dietaryCarbohydrates),
                quantity: HKQuantity(unit: .gram(), doubleValue: c),
                start: date, end: date
            )
            samples.append(s)
        }
        if let f = fat {
            let s = HKQuantitySample(
                type: HKQuantityType(.dietaryFatTotal),
                quantity: HKQuantity(unit: .gram(), doubleValue: f),
                start: date, end: date
            )
            samples.append(s)
        }
        if !samples.isEmpty {
            try await store.save(samples)
        }
    }

    /// Fetches body mass samples from the last `days` days. Used at app start to pre-populate
    /// the weight chart with data entered in other apps (e.g. Apple Health, Withings).
    func fetchRecentWeights(days: Int = 7) async -> [WeightEntry] {
        guard isAvailable else { return [] }
        let type = HKQuantityType(.bodyMass)
        let startDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: Date())
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        do {
            let results = try await descriptor.result(for: store)
            return results.map { sample in
                WeightEntry(
                    weight: sample.quantity.doubleValue(for: .gramUnit(with: .kilo)),
                    date: sample.startDate
                )
            }
        } catch {
            return []
        }
    }
}
