import SwiftUI
import SwiftData

@main
struct GabrielFuelApp: App {
    let container: ModelContainer
    @StateObject private var networkMonitor = NetworkMonitor()
    @StateObject private var healthKitService = HealthKitService()

    init() {
        do {
            container = try ModelContainer(for: FoodItem.self, LogEntry.self, WeightEntry.self, UserSettings.self, WeeklyCheckin.self)
        } catch {
            fatalError("Failed to initialize ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(networkMonitor)
                .environmentObject(healthKitService)
        }
        .modelContainer(container)
    }
}
