import Foundation
import SwiftData

/// Singleton settings record. The app always reads `settings.first` and inserts a default
/// instance if none exists. Goals are optional — nil means "no target set" and hides
/// goal indicators in the UI rather than showing 0.
@Model
class UserSettings {
    var id: UUID
    /// Daily calorie target in kcal. Default 2000.
    var dailyCalorieGoal: Double
    var proteinGoal: Double?
    var carbsGoal: Double?
    var fatGoal: Double?
    /// When true, all calorie displays switch from kcal to kJ (×4.184).
    var useKilojoules: Bool
    var healthKitSyncEnabled: Bool
    var healthKitLastSync: Date?

    init(
        id: UUID = UUID(),
        dailyCalorieGoal: Double = 2000,
        proteinGoal: Double? = nil,
        carbsGoal: Double? = nil,
        fatGoal: Double? = nil,
        useKilojoules: Bool = false,
        healthKitSyncEnabled: Bool = false
    ) {
        self.id = id
        self.dailyCalorieGoal = dailyCalorieGoal
        self.proteinGoal = proteinGoal
        self.carbsGoal = carbsGoal
        self.fatGoal = fatGoal
        self.useKilojoules = useKilojoules
        self.healthKitSyncEnabled = healthKitSyncEnabled
    }
}
