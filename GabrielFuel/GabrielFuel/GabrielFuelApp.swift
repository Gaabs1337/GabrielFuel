import SwiftUI
import SwiftData

@main
struct GabrielFuelApp: App {
    let container: ModelContainer
    @StateObject private var networkMonitor = NetworkMonitor()
    @StateObject private var healthKitService = HealthKitService()
    @StateObject private var workoutService = WorkoutService()

    init() {
        let schema = Schema([
            FoodItem.self,
            LogEntry.self,
            WeightEntry.self,
            UserSettings.self,
            WeeklyCheckin.self,
            WaterEntry.self,
            Recipe.self,
            RecipeIngredient.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Schema mismatch from a previous app version — typically because SwiftData
            // can't automatically migrate when many fields are added at once.
            // Strategy: wipe the local store on disk and rebuild a fresh one.
            // Acceptable in dev / pre-launch; before production we'd write a SchemaMigrationPlan.
            print("ModelContainer init failed (\(error)) — wiping store and retrying.")
            Self.wipeLocalStore()
            do {
                container = try ModelContainer(for: schema, configurations: [config])
            } catch {
                fatalError("Failed to initialize ModelContainer even after store wipe: \(error)")
            }
        }
    }

    /// Removes the SwiftData default store files (.store, .store-shm, .store-wal) from the
    /// Application Support directory so the next ModelContainer init creates a fresh store.
    private static func wipeLocalStore() {
        let fm = FileManager.default
        guard let appSupport = try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) else { return }

        // SwiftData uses `default.store` as the default filename.
        for suffix in ["default.store", "default.store-shm", "default.store-wal"] {
            let url = appSupport.appendingPathComponent(suffix)
            try? fm.removeItem(at: url)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(networkMonitor)
                .environmentObject(healthKitService)
                .environmentObject(workoutService)
                .task {
                    // Re-sync local notifications on app launch from current UserSettings.
                    let context = container.mainContext
                    let descriptor = FetchDescriptor<UserSettings>()
                    if let settings = (try? context.fetch(descriptor))?.first {
                        await NotificationScheduler.applyCurrentSettings(
                            wantsLoggingReminder: settings.wantsLoggingReminder,
                            loggingHour: settings.loggingReminderHour,
                            wantsCheckinReminder: settings.wantsCheckinReminder,
                            adaptiveModeEnabled: settings.adaptiveModeEnabled
                        )
                    }
                }
        }
        .modelContainer(container)
    }
}
