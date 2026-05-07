import Foundation
import SwiftData

/// One water-intake event. Date is normalised to start-of-day for grouping.
/// `amountMl` is the volume in milliliters (integer for clean display).
@Model
class WaterEntry {
    var id: UUID
    var amountMl: Int
    /// Normalised to Calendar.startOfDay for straightforward day-totals.
    var date: Date
    var createdAt: Date

    init(id: UUID = UUID(), amountMl: Int, date: Date = Date()) {
        self.id = id
        self.amountMl = amountMl
        self.date = Calendar.current.startOfDay(for: date)
        self.createdAt = Date()
    }
}
