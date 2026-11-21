import Foundation
import SwiftData

/// Centralizes the "one weight entry per calendar day" upsert rule so the Home
/// stepper, the Stats stepper, and `AddWeightSheet` all agree. Previously
/// `AddWeightSheet` always inserted a fresh row, so saving a free-text weight on a
/// day that already had an entry produced two same-day rows — duplicates that
/// skewed the trend line and the 7-day delta.
enum WeightEntryStore {
    /// The existing entry whose normalized day equals `date`'s day, if any.
    static func sameDayEntry(
        in entries: [WeightEntry],
        on date: Date,
        calendar: Calendar = .current
    ) -> WeightEntry? {
        let day = calendar.startOfDay(for: date)
        return entries.first { calendar.startOfDay(for: $0.date) == day }
    }

    /// Update the same-day entry in place if one exists, otherwise insert a new
    /// entry. Returns the affected entry and whether it was an update (vs. insert)
    /// so callers can decide how to sync (e.g. HealthKit).
    @discardableResult
    static func upsert(
        weight: Double,
        note: String?,
        date: Date,
        in context: ModelContext,
        existing: [WeightEntry],
        calendar: Calendar = .current
    ) -> (entry: WeightEntry, didUpdate: Bool) {
        if let match = sameDayEntry(in: existing, on: date, calendar: calendar) {
            match.weight = weight
            match.note = note
            return (match, true)
        }
        let entry = WeightEntry(weight: weight, date: date, note: note)
        context.insert(entry)
        return (entry, false)
    }
}

/// Remembers weigh-ins the user deleted in the app, so the foreground Health
/// import doesn't bring them straight back. The import only skips days that
/// already have a local entry — after a delete the day is empty again and the
/// same Health sample used to be re-imported on the next app open.
///
/// Keyed by day + weight: a different weigh-in on the same day (a new
/// measurement on the scale) still imports.
struct DismissedHealthWeights {
    static let storageKey = "dismissedHealthKitWeights"
    /// The import only looks 7 days back; keep a margin, then forget.
    static let retentionDays = 30

    let defaults: UserDefaults
    var calendar: Calendar = .current

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    func dismiss(weight: Double, on date: Date, now: Date = Date()) {
        var keys = Set(defaults.stringArray(forKey: Self.storageKey) ?? [])
        keys.insert(key(weight: weight, on: date))
        defaults.set(Array(pruned(keys, now: now)), forKey: Self.storageKey)
    }

    func contains(weight: Double, on date: Date) -> Bool {
        (defaults.stringArray(forKey: Self.storageKey) ?? []).contains(key(weight: weight, on: date))
    }

    private func key(weight: Double, on date: Date) -> String {
        let day = Int(calendar.startOfDay(for: date).timeIntervalSince1970)
        return "\(day)|\(Int((weight * 100).rounded()))"
    }

    private func pruned(_ keys: Set<String>, now: Date) -> Set<String> {
        guard let cutoff = calendar.date(byAdding: .day, value: -Self.retentionDays,
                                         to: calendar.startOfDay(for: now)) else { return keys }
        return keys.filter { key in
            guard let day = key.split(separator: "|").first.flatMap({ TimeInterval($0) }) else { return false }
            return day >= cutoff.timeIntervalSince1970
        }
    }
}

/// A body-mass sample read from Health, with its real timestamp. `WeightEntry`
/// normalises dates to midnight, which made "newest sample of the day" unknowable.
struct HealthWeightSample: Equatable {
    let weight: Double
    let date: Date
}

extension WeightEntryStore {
    /// Health weigh-ins to insert locally: at most one per day, never on a day
    /// that already has a local entry, and never one the user deleted in the app.
    ///
    /// The first sample of the day wins: the morning weight is the comparable
    /// one (evening readings run 0.5–1 kg heavier). A deleted sample also
    /// rejects every earlier sample that day, so deleting the day's weight never
    /// resurrects another reading in its place; only a measurement taken after
    /// the deleted one counts as new data.
    static func healthKitImports(
        from healthWeights: [HealthWeightSample],
        localDays: Set<Date>,
        dismissed: DismissedHealthWeights,
        calendar: Calendar = .current
    ) -> [HealthWeightSample] {
        let byDay = Dictionary(grouping: healthWeights) { calendar.startOfDay(for: $0.date) }
        var imports: [HealthWeightSample] = []
        for (day, samples) in byDay where !localDays.contains(day) {
            let lastDismissed = samples
                .filter { dismissed.contains(weight: $0.weight, on: $0.date) }
                .map(\.date)
                .max()
            let candidates = samples
                .filter { sample in lastDismissed.map { sample.date > $0 } ?? true }
                .sorted { $0.date < $1.date }
            if let morning = candidates.first { imports.append(morning) }
        }
        return imports.sorted { $0.date > $1.date }
    }
}
