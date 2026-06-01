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
