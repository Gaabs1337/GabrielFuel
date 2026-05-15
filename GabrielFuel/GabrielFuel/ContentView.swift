import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @Query private var weightEntries: [WeightEntry]
    @Query private var entries: [LogEntry]

    // Tab tag 2 is reserved for the centre "+", which is not a selectable tab.
    @State private var selectedTab: Int = 0
    @State private var showAddSheet: Bool = false
    @State private var addPath: AddFoodPath? = nil
    @State private var pendingPath: AddFoodPath? = nil
    @State private var presentingAddFoodSheet: Bool = false
    @State private var presentingTab: AddFoodTab = .search
    @State private var presentingMeal: MealType = .breakfast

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
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case 0: HomeView()
                case 1: StatsView()
                case 3: FoodDatabaseView()
                case 4: SettingsView()
                default: HomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 96pt accounts for tab-bar height + elevated centre "+" + home indicator.
            .padding(.bottom, 96)

            CustomTabBar(selectedTab: $selectedTab, showAddSheet: $showAddSheet)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .sheet(isPresented: $showAddSheet, onDismiss: {
            // onDismiss fires AFTER the iOS dismiss animation completes, so
            // chaining a new .sheet(isPresented:) flip here is safe — no
            // timing constant needed.
            guard let p = pendingPath else { return }
            pendingPath = nil
            presentingTab = mapPathToTab(p)
            presentingMeal = MealType.suggestedForCurrentTime()
            presentingAddFoodSheet = true
        }) {
            AddFoodActionSheet(selectedPath: $addPath)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: addPath) { _, newPath in
            guard let p = newPath else { return }
            // Queue the path; presenting logic runs in onDismiss above.
            // pendingPath shields onDismiss from the addPath = nil reset.
            pendingPath = p
            addPath = nil
            showAddSheet = false
        }
        .sheet(isPresented: $presentingAddFoodSheet) {
            AddFoodSheet(
                mealType: presentingMeal,
                date: Date(),
                initialTab: presentingTab
            )
        }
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

    private func mapPathToTab(_ path: AddFoodPath) -> AddFoodTab {
        switch path {
        case .search:  return .search
        case .barcode: return .barcode
        case .quick:   return .quickAdd
        case .recipe:  return .recipe
        }
    }
}
