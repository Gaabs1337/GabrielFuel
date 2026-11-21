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
    case insufficientHistory  // confidence counts pass, but <14d usable trend
    case insufficientWeighings
    case insufficientLogDays
    case highVariance         // STDEV gate (period/water spike)
    case userSkipped
    case userEdited
    case adherenceGap         // Ate clearly above/below target; target follows real TDEE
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
    /// Days in the 14-day window logged to at least half the target.
    var completeLogDays14d: Int = 0
    /// Average complete-day intake of the last 7 days minus the target (negative = under).
    var adherenceGap7d: Double? = nil
}

/// How much evidence supports an adaptive projection. This is intentionally a
/// coarse product concept rather than a statistical confidence interval: the
/// app communicates data quality without pretending body weight is deterministic.
enum ForecastConfidence: String, Equatable {
    case low
    case medium
    case high

    var displayName: String {
        switch self {
        case .low: return "Noch unsicher"
        case .medium: return "Solide Datenbasis"
        case .high: return "Starke Datenbasis"
        }
    }
}

/// Transparent inputs used to grade a forecast. Counts are distinct calendar
/// days so several weigh-ins or meals on one day cannot inflate quality.
struct ForecastEvidence: Equatable {
    let weighInDays14: Int
    let logDays14: Int
    let trendHistoryDays: Int
    let weeklyRateStddev: Double?

    static let unknown = ForecastEvidence(
        weighInDays14: 0,
        logDays14: 0,
        trendHistoryDays: 0,
        weeklyRateStddev: nil
    )
}

/// A deliberately honest arrival corridor. `likelyWeeks` is the current
/// trajectory; earliest/latest widen it according to evidence quality.
struct ForecastWindow: Equatable {
    let earliestWeeks: Double
    let likelyWeeks: Double
    let latestWeeks: Double
    let kgPerWeek: Double
    let confidence: ForecastConfidence
    let evidence: ForecastEvidence
}

/// Pure, non-persisted summary for the seven-day review card.
struct WeeklyReviewSummary: Equatable {
    enum Pace: Equatable {
        case onTrack
        case fasterThanPlanned
        case slowerThanPlanned
        case oppositeDirection
        case maintaining
        case insufficientWeightData
    }

    let observedRateKgPerWeek: Double?
    let goalRateKgPerWeek: Double
    let averageCaloriesPerLoggedDay: Double?
    let calorieTarget: Double
    let logDays: Int
    let weighInDays: Int
    let pace: Pace
    let confidence: ForecastConfidence
}

/// Validated target state applied after an achieved goal. Keeping this pure
/// prevents UI direction choices from ever persisting a rate with the wrong sign.
struct GoalTransitionPlan: Equatable {
    let mode: GoalMode
    let weeklyRateKg: Double
    let targetWeightKg: Double?
}


/// The one definition of a day "in goal": within ±10 % of the calorie target,
/// matching the adherence tolerance. Used by the heatmap, week rings and the
/// goal celebration so the same day never reads green in one place and not another.
enum DayGoalWindow {
    static let lower = 0.90
    static let upper = 1.10

    static func contains(kcal: Double, goal: Double) -> Bool {
        guard goal > 0 else { return false }
        let ratio = kcal / goal
        return ratio >= lower && ratio <= upper
    }
}
