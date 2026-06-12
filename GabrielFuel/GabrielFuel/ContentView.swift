import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @Query private var weightEntries: [WeightEntry]
    @Query private var entries: [LogEntry]

    @State private var selectedTab: Int = 0

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    /// True only for genuinely fresh installs. Users with existing data (LogEntries
    /// from Phase 1 testing) skip onboarding — the flag itself is persisted in `.task`
    /// below, NOT here: mutating the model during body evaluation re-triggered view
    /// updates and could race the singleton insert.
    private var shouldShowOnboarding: Bool {
        entries.isEmpty && !currentSettings.hasSeenOnboarding
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case 0: HomeView()
                case 1: StatsView()
                case 2: RezepteView()
                case 3: SettingsView()
                default: HomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 70pt: ScrollViews in iOS 17+ silently add a small safe-area
            // bottom inset of their own, so the visible gap was ~15pt with
            // the 80pt setting. Down to 70 + zero inner padding to bring
            // the last card right up against the tab bar's top edge.
            .padding(.bottom, 70)

            CustomTabBar(selectedTab: $selectedTab)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .fullScreenCover(isPresented: .constant(shouldShowOnboarding)) {
            OnboardingFlow(settings: currentSettings)
        }
        .task {
            dedupeSettingsIfNeeded()
            // Upgrade path: existing data means the user already knows the app.
            if !entries.isEmpty && !currentSettings.hasSeenOnboarding {
                currentSettings.hasSeenOnboarding = true
            }
            await importHealthKitWeights()
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-import on every foreground pass so weights logged on the watch /
            // in Health while the app was backgrounded show up without a relaunch.
            if phase == .active {
                Task { await importHealthKitWeights() }
            }
        }
    }

    /// Imports body-mass samples written by OTHER apps into the local store.
    /// One entry per day: only days without a local entry are imported, and the
    /// newest HK sample wins when a day has several (morning + evening weigh-in
    /// previously created duplicate rows for the same day).
    private func importHealthKitWeights() async {
        guard settings.first?.healthKitSyncEnabled == true else { return }
        let hkWeights = await healthKitService.fetchRecentWeights(days: 7)
        guard !hkWeights.isEmpty else { return }
        let cal = Calendar.current
        var coveredDays = Set(weightEntries.map { cal.startOfDay(for: $0.date) })
        // Newest first so the first sample we see for a day is the latest measurement.
        for hkEntry in hkWeights.sorted(by: { $0.date > $1.date }) {
            let day = cal.startOfDay(for: hkEntry.date)
            guard !coveredDays.contains(day) else { continue }
            coveredDays.insert(day)
            modelContext.insert(WeightEntry(weight: hkEntry.weight, date: hkEntry.date))
        }
        try? modelContext.save()
    }

    /// One-time repair: earlier builds could insert more than one UserSettings row
    /// (every view recreated the "singleton" while the @Query was still empty).
    /// All readers use `settings.first`, so surplus rows made goal/sync state flip
    /// nondeterministically. Keep the row that finished onboarding, drop the rest.
    private func dedupeSettingsIfNeeded() {
        let all = (try? modelContext.fetch(FetchDescriptor<UserSettings>())) ?? []
        guard all.count > 1 else { return }
        let keeper = all.first(where: { $0.hasSeenOnboarding }) ?? all[0]
        for surplus in all where surplus !== keeper {
            modelContext.delete(surplus)
        }
        try? modelContext.save()
    }
}
