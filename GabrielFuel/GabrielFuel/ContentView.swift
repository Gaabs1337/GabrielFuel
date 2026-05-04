import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @Query private var weightEntries: [WeightEntry]

    var body: some View {
        TabView {
            HomeView()
                .tabItem {
                    Label("Heute", systemImage: "house.fill")
                }

            StatsView()
                .tabItem {
                    Label("Statistiken", systemImage: "chart.bar.fill")
                }

            FoodDatabaseView()
                .tabItem {
                    Label("Lebensmittel", systemImage: "fork.knife")
                }

            SettingsView()
                .tabItem {
                    Label("Einstellungen", systemImage: "gearshape.fill")
                }
        }
        .tint(.orange)
        .task {
            guard settings.first?.healthKitSyncEnabled == true else { return }
            let hkWeights = await healthKitService.fetchRecentWeights(days: 7)
            let existingDates = Set(weightEntries.map { Calendar.current.startOfDay(for: $0.date) })
            for hkEntry in hkWeights {
                let day = Calendar.current.startOfDay(for: hkEntry.date)
                if !existingDates.contains(day) {
                    modelContext.insert(WeightEntry(weight: hkEntry.weight, date: hkEntry.date))
                }
            }
        }
    }
}
