import Foundation
import SwiftData

/// Singleton settings record. The app always reads `settings.first` and inserts a default
/// instance if none exists. Goals are optional — nil means "no target set" and hides
/// goal indicators in the UI rather than showing 0.
@Model
class UserSettings {
    var id: UUID
    /// Daily calorie target in kcal. Default 2000. Always reflects the *currently active*
    /// goal — when adaptive mode is on, this is the latest accepted recommendation.
    var dailyCalorieGoal: Double
    var proteinGoal: Double?
    var carbsGoal: Double?
    var fatGoal: Double?
    /// When true, all calorie displays switch from kcal to kJ (×4.184).
    var useKilojoules: Bool
    var healthKitSyncEnabled: Bool
    var healthKitLastSync: Date?

    // MARK: Adaptive mode (Phase 2)

    /// Master switch. When false, all adaptive-related fields are inert; static behavior preserved.
    var adaptiveModeEnabled: Bool

    // Demographics (Tier 2 onboarding) — all nil when adaptive mode never activated
    var sexRaw: String?
    var birthYear: Int?
    var heightCm: Double?

    // Goal definition
    var goalModeRaw: String?
    var weeklyRateKg: Double?
    var targetWeightKg: Double?

    // TDEE state (computed at activation; recalibrated per check-in)
    var initialTDEE: Double?
    var tdeeSourceRaw: String?
    var tdeeLastRecalibratedAt: Date?

    // Last static target before switching to adaptive (for clean revert on toggle off)
    var lastStaticGoal: Double?

    var sex: Sex? {
        get { sexRaw.flatMap(Sex.init) }
        set { sexRaw = newValue?.rawValue }
    }
    var goalMode: GoalMode? {
        get { goalModeRaw.flatMap(GoalMode.init) }
        set { goalModeRaw = newValue?.rawValue }
    }
    var tdeeSource: TDEESource? {
        get { tdeeSourceRaw.flatMap(TDEESource.init) }
        set { tdeeSourceRaw = newValue?.rawValue }
    }

    init(
        id: UUID = UUID(),
        dailyCalorieGoal: Double = 2000,
        proteinGoal: Double? = nil,
        carbsGoal: Double? = nil,
        fatGoal: Double? = nil,
        useKilojoules: Bool = false,
        healthKitSyncEnabled: Bool = false,
        adaptiveModeEnabled: Bool = false
    ) {
        self.id = id
        self.dailyCalorieGoal = dailyCalorieGoal
        self.proteinGoal = proteinGoal
        self.carbsGoal = carbsGoal
        self.fatGoal = fatGoal
        self.useKilojoules = useKilojoules
        self.healthKitSyncEnabled = healthKitSyncEnabled
        self.adaptiveModeEnabled = adaptiveModeEnabled
    }
}
