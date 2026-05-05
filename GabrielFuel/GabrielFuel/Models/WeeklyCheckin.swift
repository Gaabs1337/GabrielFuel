import Foundation
import SwiftData

/// Audit trail of every weekly adjustment recommendation. One row per Sunday (uniqueness
/// enforced by application logic, not DB constraint — SwiftData lacks unique indexes in
/// iOS 17). Includes a snapshot of the underlying data for "why this number?" UI and for
/// next week's TDEE drift detection.
@Model
class WeeklyCheckin {
    var id: UUID
    /// Sunday of the week this check-in covers (start-of-day normalized).
    var date: Date
    var statusRaw: String
    var oldTarget: Double
    var suggestedTarget: Double?
    var appliedTarget: Double?
    var reasonCodeRaw: String

    // Data snapshot (for audit trail + drift detection)
    var trendWeight: Double?
    var trendChange14d: Double?
    var avgCaloriesLogged14d: Double?
    var tdeeEstimate: Double?
    var weighingsCount7d: Int
    var logDaysCount7d: Int
    var trendStddev7d: Double?

    var createdAt: Date

    var status: CheckinStatus {
        get { CheckinStatus(rawValue: statusRaw) ?? .ignored }
        set { statusRaw = newValue.rawValue }
    }

    var reasonCode: ReasonCode {
        get { ReasonCode(rawValue: reasonCodeRaw) ?? .trendOnTrack }
        set { reasonCodeRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        date: Date,
        status: CheckinStatus,
        oldTarget: Double,
        suggestedTarget: Double? = nil,
        appliedTarget: Double? = nil,
        reasonCode: ReasonCode,
        trendWeight: Double? = nil,
        trendChange14d: Double? = nil,
        avgCaloriesLogged14d: Double? = nil,
        tdeeEstimate: Double? = nil,
        weighingsCount7d: Int = 0,
        logDaysCount7d: Int = 0,
        trendStddev7d: Double? = nil
    ) {
        self.id = id
        self.date = Calendar.current.startOfDay(for: date)
        self.statusRaw = status.rawValue
        self.oldTarget = oldTarget
        self.suggestedTarget = suggestedTarget
        self.appliedTarget = appliedTarget
        self.reasonCodeRaw = reasonCode.rawValue
        self.trendWeight = trendWeight
        self.trendChange14d = trendChange14d
        self.avgCaloriesLogged14d = avgCaloriesLogged14d
        self.tdeeEstimate = tdeeEstimate
        self.weighingsCount7d = weighingsCount7d
        self.logDaysCount7d = logDaysCount7d
        self.trendStddev7d = trendStddev7d
        self.createdAt = Date()
    }
}
