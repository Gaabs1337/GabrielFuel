import Foundation

/// Pure day-filtering helpers for water entries. Mirrors the inline filtering that
/// `WaterCard` and `AddWaterSheet` both need, so the running total and the
/// swipe-to-delete "today" list operate on exactly the same set of entries.
enum WaterEntryStore {
    /// Entries logged on `date`'s calendar day, in insertion order.
    static func entries(
        on date: Date,
        in entries: [WaterEntry],
        calendar: Calendar = .current
    ) -> [WaterEntry] {
        let day = calendar.startOfDay(for: date)
        return entries.filter { calendar.startOfDay(for: $0.date) == day }
    }

    /// Total milliliters logged on `date`'s calendar day.
    static func total(
        on date: Date,
        in entries: [WaterEntry],
        calendar: Calendar = .current
    ) -> Int {
        Self.entries(on: date, in: entries, calendar: calendar).reduce(0) { $0 + $1.amountMl }
    }
}
