import Foundation

/// Days the user marked as "not everything logged". The adaptive algorithm skips
/// them, so a half-logged 900-kcal day can't teach it a too-low energy need.
/// Stored as local "yyyy-MM-dd" keys in UserDefaults (and carried in backups).
enum IncompleteDays {
    static let storageKey = "incompleteDays"

    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func markedKeys(defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: storageKey) ?? [])
    }

    static func isMarked(_ date: Date, defaults: UserDefaults = .standard) -> Bool {
        markedKeys(defaults: defaults).contains(key(for: date))
    }

    static func setMarked(_ marked: Bool, for date: Date, defaults: UserDefaults = .standard) {
        var keys = markedKeys(defaults: defaults)
        if marked { keys.insert(key(for: date)) } else { keys.remove(key(for: date)) }
        defaults.set(keys.sorted(), forKey: storageKey)
    }
}
