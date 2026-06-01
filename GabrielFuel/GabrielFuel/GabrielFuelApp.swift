import SwiftUI
import SwiftData

/// Versioned schema for v1 (App Store launch). When changing models, snapshot the v1
/// types into a `SchemaV1` enum below and add a new `SchemaV2` with the new shape, then
/// register a `MigrationStage` in `AppMigrationPlan.stages`.
///
/// Audit fix I-7 (deferred — see TODO below): Stage 10B added the optional property
/// `UserSettings.adaptiveBannerDismissedAt` without bumping the schema. SwiftData handles
/// optional property additions as automatic lightweight migrations and the `wipe+retry`
/// fallback in `GabrielFuelApp.init` catches any catastrophic mismatch. A proper SchemaV2
/// snapshot would require freezing a copy of every model class as it existed in SchemaV1
/// (so the migration plan can reason about both shapes simultaneously) which is too
/// invasive to land in this audit batch. See `docs/superpowers/audit-2026-05-16.md` I-7.
///
/// TODO(v1.1): Snapshot SchemaV1 model classes (UserSettingsV1, …) and declare SchemaV2
/// with the current property set + a `.lightweight` MigrationStage so future TestFlight
/// updates ship with explicit migration intent instead of relying on SwiftData's implicit
/// best-effort path.
///
/// SchemaV1 is the launch baseline; FoodItem uses the per-100 model as of 2026-05-25
/// (canonical `caloriesPer100` base + `[ServingOption]`, per-serving values computed).
/// The model list below references the model *types*, so the changed shapes are picked
/// up automatically — no list edit required (pre-launch dev stores wipe via the
/// `wipe+retry` fallback in `GabrielFuelApp.init`).
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [
            FoodItem.self,
            LogEntry.self,
            WeightEntry.self,
            UserSettings.self,
            WeeklyCheckin.self,
            WaterEntry.self,
            Recipe.self,
            RecipeIngredient.self
        ]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

@main
struct GabrielFuelApp: App {
    let container: ModelContainer
    @StateObject private var networkMonitor = NetworkMonitor()
    @StateObject private var healthKitService = HealthKitService()
    @StateObject private var workoutService = WorkoutService()

    init() {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            container = try ModelContainer(
                for: schema,
                migrationPlan: AppMigrationPlan.self,
                configurations: [config]
            )
        } catch {
            // Pre-v1 dev databases may still exist on simulators / TestFlight builds without
            // a registered migration. Wipe + retry stays as last-resort fallback. Once v1 ships
            // and SchemaV2 is added, this branch should rarely fire (migrations handle it).
            print("ModelContainer init failed (\(error)) — wiping store and retrying.")
            Self.wipeStore(at: config.url)
            do {
                container = try ModelContainer(
                    for: schema,
                    migrationPlan: AppMigrationPlan.self,
                    configurations: [config]
                )
            } catch {
                fatalError("Failed to initialize ModelContainer even after store wipe: \(error)")
            }
        }

        #if DEBUG
        // Populate the store with a realistic snapshot on first launch so the UI can be
        // reviewed without manual entry. No-op once any LogEntry exists.
        DummyDataSeeder.seedIfEmpty(context: container.mainContext)
        #endif
    }

    /// Deletes the SwiftData store and its `-shm`/`-wal` sidecars at the URL SwiftData actually
    /// opened. Must use `ModelConfiguration.url` rather than a hand-computed Application Support
    /// path: the app-group entitlement makes the default store resolve into the App Group
    /// container, so wiping the sandbox path would leave the live (corrupt) store untouched and
    /// turn the wipe+retry fallback into an unrecoverable launch crash.
    static func wipeStore(at storeURL: URL) {
        let fm = FileManager.default
        let directory = storeURL.deletingLastPathComponent()
        let storeName = storeURL.lastPathComponent
        for name in [storeName, storeName + "-shm", storeName + "-wal"] {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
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
