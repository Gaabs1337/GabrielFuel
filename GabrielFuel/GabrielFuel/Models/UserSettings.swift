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

    // Onboarding state
    var hasSeenOnboarding: Bool = false

    // Notification preferences (scheduling implemented in Wave D).
    // On-by-default at 19:00: the daily logging reminder is the core habit anchor.
    // This is purely an INTENT default — NotificationScheduler.applyCurrentSettings
    // only schedules when OS notification permission is actually .authorized, so a
    // fresh install schedules nothing until the user grants permission (in onboarding
    // OR later in iOS Settings), at which point the next launch wires up the reminder.
    var wantsLoggingReminder: Bool = true
    var loggingReminderHour: Int? = 19    // 0-23, e.g. 19 = 7pm daily reminder
    var wantsCheckinReminder: Bool = false // Sunday adaptive check-in reminder

    // Water tracking (Wave D)
    var dailyWaterGoalMl: Int = 2000

    // Stage 10B: Adaptive-mode banner snooze. When set, the Home banner promoting
    // adaptive mode is hidden until 14 days have elapsed since this timestamp.
    var adaptiveBannerDismissedAt: Date? = nil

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
        adaptiveModeEnabled: Bool = false,
        hasSeenOnboarding: Bool = false
    ) {
        self.id = id
        self.dailyCalorieGoal = dailyCalorieGoal
        self.proteinGoal = proteinGoal
        self.carbsGoal = carbsGoal
        self.fatGoal = fatGoal
        self.useKilojoules = useKilojoules
        self.healthKitSyncEnabled = healthKitSyncEnabled
        self.adaptiveModeEnabled = adaptiveModeEnabled
        self.hasSeenOnboarding = hasSeenOnboarding
    }
}

extension ModelContext {
    /// Returns the first `UserSettings` row in the store, or — if none exists yet — creates
    /// one, inserts it (rooted in this context), and returns it. Replaces the unsafe
    /// `settings.first ?? UserSettings()` pattern: that fallback produced an orphan
    /// in-memory instance, so first-session mutations (banner dismissal, healthKitLastSync)
    /// silently no-op'd. Audit fix I-1.
    func ensuredUserSettings(from existing: [UserSettings]) -> UserSettings {
        if let s = existing.first { return s }
        // The @Query array lags within a render pass: two call sites in the same
        // body evaluation would each insert "the" singleton. The store fetch sees
        // pending (unsaved) inserts, so the second caller finds the first one's row.
        if let s = (try? fetch(FetchDescriptor<UserSettings>()))?.first { return s }
        let s = UserSettings()
        self.insert(s)
        return s
    }
}
