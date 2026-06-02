import Foundation

// Every enum in this file is persisted via a `*Raw: String` field on a SwiftData @Model and
// surfaced through a computed enum getter. The `rawValue` strings are part of the on-disk
// SchemaV1 contract — do NOT rename a case (which changes the implicit rawValue) without
// adding a `.custom` migration stage that translates old rows. Locked by
// `PersistedSchemaStabilityTests` (every enum below has a dedicated `*_rawValues_locked` test).

/// Biological sex used by Mifflin-St. Jeor BMR formula. Only used as a Tier-4 fallback
/// when no HealthKit data is available — real-world data overrides demographics within ~14 days.
enum Sex: String, Codable {
    case male
    case female
}

/// User's intended weight trajectory.
enum GoalMode: String, Codable, CaseIterable {
    case cut       // Negative weeklyRateKg
    case maintain  // weeklyRateKg = 0
    case bulk      // Positive weeklyRateKg

    var displayName: String {
        switch self {
        case .cut: return "Cut"
        case .maintain: return "Maintain"
        case .bulk: return "Bulk"
        }
    }

    /// Returns whether the given weight delta is "positive progress" given this goal mode.
    /// Cut → losing weight is good (negative delta). Bulk → gaining is good (positive delta).
    /// Maintain → no direction; only tiny deltas (within the neutral band) are "good".
    /// Audit fix I-8. Pass `nil` to default to .maintain semantics.
    static func trendIsPositive(delta: Double, mode: GoalMode?) -> Bool {
        let neutralThreshold = 0.05 // kg — same band the trend-pill uses for the "→" arrow
        switch mode ?? .maintain {
        case .cut: return delta < -neutralThreshold
        case .bulk: return delta > neutralThreshold
        case .maintain: return abs(delta) < neutralThreshold
        }
    }
}

/// Tier of data used for the initial TDEE estimate. Surfaced in UI for transparency.
enum TDEESource: String, Codable {
    case userData       // Tier 1: ≥14d logging + ≥5 weighings
    case healthKitEnergy // Tier 2: Apple Watch basalEnergy + activeEnergy
    case healthKitSteps // Tier 3: HealthKit stepCount + Mifflin BMR
    case mifflin        // Tier 4: Pure Mifflin × 1.5 fallback

    var displayName: String {
        switch self {
        case .userData: return "Eigene Daten"
        case .healthKitEnergy: return "Apple Watch"
        case .healthKitSteps: return "Schrittdaten"
        case .mifflin: return "Schätzung"
        }
    }
}

/// Lifecycle status of one weekly check-in.
enum CheckinStatus: String, Codable {
    case applied          // User accepted the suggestion as-is
    case edited           // User modified the suggested target
    case skipped          // User explicitly skipped this week
    case ignored          // Week passed with no user action
    case insufficientData // Confidence gate refused to suggest
}

/// Why the algorithm produced the result it did. Drives UI explanation strings.
enum ReasonCode: String, Codable {
    case trendOnTrack         // No adjustment needed
    case trendLag             // Losing slower than goal → reduce kcal
    case trendOverpace        // Losing faster than goal → increase kcal
    case trendOpposed         // Trend in opposite direction
    case plateau              // 4+ weeks no movement
    case insufficientWeighings
    case insufficientLogDays
    case highVariance         // STDEV gate (period/water spike)
    case userSkipped
    case userEdited
}

/// Result of running the algorithm for one week. The view layer renders this directly.
struct AdjustmentSuggestion: Equatable {
    /// Suggested target after clamping & quantization. nil iff confidenceGateFailed.
    let suggestedTarget: Double?
    let oldTarget: Double
    /// suggestedTarget − oldTarget, nil when no suggestion.
    let kcalDiff: Double?
    let reasonCode: ReasonCode
    /// True when math wanted >150 kcal change but got clamped — UI shows "over ~N weeks" hint.
    let multiWeekConvergence: Bool
    /// Snapshot of the inputs, persisted into WeeklyCheckin for audit trail + drift detection.
    let dataSnapshot: DataSnapshot
}

/// Underlying numeric state at the moment a suggestion was computed.
struct DataSnapshot: Equatable {
    let trendWeight: Double?
    let trendChange14d: Double?
    let avgCaloriesLogged14d: Double?
    let tdeeEstimate: Double?
    let weighingsCount7d: Int
    let logDaysCount7d: Int
    let trendStddev7d: Double?
}
