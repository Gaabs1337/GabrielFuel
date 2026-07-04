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
    /// Global add-sheet (centre FAB + widget deep link). Independent of the
    /// per-meal-slot sheet HomeView owns — always logs to today with a
    /// time-of-day meal default.
    @State private var showGlobalAdd = false
    @State private var globalAddMeal: MealType = .breakfast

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

            CustomTabBar(selectedTab: $selectedTab) {
                presentGlobalAdd()
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .sheet(isPresented: $showGlobalAdd) {
            AddFoodSheet(mealType: globalAddMeal, date: Date())
        }
        // Daily-reminder tap or its "Jetzt loggen" action → straight to logging.
        .onReceive(NotificationCenter.default.publisher(for: .gfOpenAddSheet)) { _ in
            selectedTab = 0
            presentGlobalAdd()
        }
        // Widget deep link: the home-screen "+" routes here (gabrielfuel://add).
        .onOpenURL { url in
            guard url.scheme == "gabrielfuel" else { return }
            if url.host == "add" {
                // Land on Home first: the sheet opens over whatever tab was last
                // active, and after logging the user expects to see today's slots.
                selectedTab = 0
                presentGlobalAdd()
            }
        }
        .fullScreenCover(isPresented: .constant(shouldShowOnboarding)) {
            OnboardingFlow(settings: currentSettings)
        }
        .task {
            dedupeSettingsIfNeeded()
            // Upgrade path: existing data means the user already knows the app.
            if !entries.isEmpty && !currentSettings.hasSeenOnboarding {
                currentSettings.hasSeenOnboarding = true
            }
            drainWaterOutbox()
            await importHealthKitWeights()
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-import on every foreground pass so weights logged on the watch /
            // in Health while the app was backgrounded show up without a relaunch,
            // and widget water taps reconcile into SwiftData.
            if phase == .active {
                drainWaterOutbox()
                Task { await importHealthKitWeights() }
            }
        }
    }

    /// One pending widget water tap. KEEP IN SYNC with the struct of the same
    /// name in WaterIntent.swift (widget target) — shared JSON contract.
    private struct PendingWaterLog: Codable {
        let timestamp: Double
        let ml: Int
    }

    /// Moves water logged via the interactive widget (App-Group outbox) into
    /// SwiftData. The widget process can't open the store, so taps queue up as
    /// JSON and reconcile here on every foreground pass.
    private func drainWaterOutbox() {
        guard let defaults = UserDefaults(suiteName: WidgetSnapshotWriter.appGroup),
              let data = defaults.data(forKey: "fuelWaterOutbox"),
              let pending = try? JSONDecoder().decode([PendingWaterLog].self, from: data),
              !pending.isEmpty else { return }
        for log in pending {
            modelContext.insert(WaterEntry(
                amountMl: log.ml,
                date: Date(timeIntervalSince1970: log.timestamp)
            ))
        }
        defaults.removeObject(forKey: "fuelWaterOutbox")
        try? modelContext.save()
    }

    private func presentGlobalAdd() {
        globalAddMeal = MealType.suggestedForCurrentTime()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        showGlobalAdd = true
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
