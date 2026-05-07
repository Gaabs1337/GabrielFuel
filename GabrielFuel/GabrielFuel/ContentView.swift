import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @Query private var weightEntries: [WeightEntry]
    @Query private var entries: [LogEntry]

    private var currentSettings: UserSettings {
        if let s = settings.first { return s }
        let s = UserSettings()
        modelContext.insert(s)
        return s
    }

    /// True only for genuinely fresh installs. If the user already has data
    /// (LogEntries from Phase 1 testing), set the flag and skip onboarding.
    private var shouldShowOnboarding: Bool {
        // If entries exist, this is an upgrade from Phase 1 — auto-mark seen.
        if !entries.isEmpty && !currentSettings.hasSeenOnboarding {
            currentSettings.hasSeenOnboarding = true
            return false
        }
        return !currentSettings.hasSeenOnboarding
    }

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
        .fullScreenCover(isPresented: .constant(shouldShowOnboarding)) {
            OnboardingFlow(settings: currentSettings)
        }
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
