import Foundation
import SwiftData

/// A single body-weight measurement. Date is normalised to start-of-day.
/// Entries imported from HealthKit are indistinguishable at the model level —
/// deduplication is handled in `HealthKitService` via HKSource checks.
@Model
class WeightEntry {
    var id: UUID
    /// Weight in kilograms.
    var weight: Double
    var date: Date
    /// Optional free-text context, e.g. "nach dem Urlaub".
    var note: String?

    init(id: UUID = UUID(), weight: Double, date: Date = Date(), note: String? = nil) {
        self.id = id
        self.weight = weight
        self.date = Calendar.current.startOfDay(for: date)
        self.note = note
    }
}
