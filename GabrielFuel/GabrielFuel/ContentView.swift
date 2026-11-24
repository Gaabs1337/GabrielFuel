import SwiftUI
import SwiftData

struct ContentView: View {
    /// Test-only escape hatch for repeatedly exercising a real first launch in
    /// the same Simulator process/container. Production always uses the persisted
    /// settings + entry state below.
    var forceOnboardingForUITests = false

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @Query private var entries: [LogEntry]

    init(forceOnboardingForUITests: Bool = false) {
        self.forceOnboardingForUITests = forceOnboardingForUITests
        // This view only checks whether any log exists. Fetching the full diary
        // here duplicated HomeView's history load on every app launch.
        var descriptor = FetchDescriptor<LogEntry>()
        descriptor.fetchLimit = 1
        _entries = Query(descriptor)
    }

    @State private var selectedTab: Int = 0
    /// Global add-sheet (centre FAB + widget deep link). Independent of the
    /// per-meal-slot sheet HomeView owns — always logs to today with a
    /// time-of-day meal default.
    @State private var showGlobalAdd = false
    @State private var globalAddMeal: MealType = .breakfast
    /// A day the stats sheet asked Home to show; Home clears it once applied.
    @State private var requestedHomeDate: Date?
    @State private var showFastingSheet = false

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    /// True only for genuinely fresh installs. Users with existing data (LogEntries
    /// from Phase 1 testing) skip onboarding — the flag itself is persisted in `.task`
    /// below, NOT here: mutating the model during body evaluation re-triggered view
    /// updates and could race the singleton insert.
    private var shouldShowOnboarding: Bool {
        forceOnboardingForUITests || (entries.isEmpty && !currentSettings.hasSeenOnboarding)
    }

    var body: some View {
        Group {
            if shouldShowOnboarding {
                // A genuine first launch gets its own root instead of a cover
                // presented during the first render pass. Besides eliminating a
                // cold-launch presentation race, this keeps the tab bar and its
                // accessibility elements completely out of the onboarding flow.
                OnboardingFlow(settings: currentSettings)
            } else {
                mainApp
            }
        }
        .task {
            OfflineProductPack.shared.warmUp()   // decodes off the main thread
            dedupeSettingsIfNeeded()
            // Upgrade path: existing data means the user already knows the app.
            if !entries.isEmpty && !currentSettings.hasSeenOnboarding {
                currentSettings.hasSeenOnboarding = true
            }
            drainWaterOutbox()
            consumePendingOpenAdd()
            BackupService.runAutomaticBackupIfDue(context: modelContext)
            await importHealthKitWeights()
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-import on every foreground pass so weights logged on the watch /
            // in Health while the app was backgrounded show up without a relaunch,
            // and widget water taps reconcile into SwiftData.
            if phase == .background { scheduleWeeklyRecap() }
            if phase == .active {
                FastingStore.shared.syncSideEffects()
                scheduleWeeklyRecap()
                drainWaterOutbox()
                consumePendingOpenAdd()
                if currentSettings.healthKitSyncEnabled { StepWidgetSync.shared.refresh() }
                Task { await importHealthKitWeights() }
            }
        }
    }

    private var mainApp: some View {
        // A plain VStack, not an overlay or safeAreaInset. An overlay let rows
        // scroll BEHIND the bar, and the band above it swallowed taps ("entries
        // don't react" TestFlight feedback). safeAreaInset never reached the
        // tabs' scroll views: the NavigationStack in each tab swallowed it, so
        // the last ~70 pt of every tab (Home's water card) sat unreachable
        // under the bar. Stacked, each tab simply ends where the bar begins.
        VStack(spacing: 0) {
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
            // The FAB rises above the bar, so it draws over the tab content.
            .zIndex(0)

            CustomTabBar(selectedTab: $selectedTab) {
                presentGlobalAdd()
            }
            .zIndex(1)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Home holds its log moment (ring pop, goal celebration) until this closes.
        .environment(\.globalAddSheetPresented, showGlobalAdd)
        .environment(\.homeDateRequest, $requestedHomeDate)
        .onReceive(NotificationCenter.default.publisher(for: .gfOpenStats)) { _ in
            selectedTab = 1
        }
        // Siri / Shortcuts.
        .onReceive(NotificationCenter.default.publisher(for: .gfDrainWaterOutbox)) { _ in
            drainWaterOutbox()
        }
        .onReceive(NotificationCenter.default.publisher(for: .gfOpenDay)) { note in
            guard let date = note.object as? Date else { return }
            requestedHomeDate = date
            selectedTab = 0
        }
        .sheet(isPresented: $showFastingSheet) {
            FastingSheet(lastMealAt: entries
                .filter { $0.calories >= FastingStore.breakingKcal && $0.createdAt > Date().addingTimeInterval(-86_400) }
                .map(\.createdAt).max())
        }
        .sheet(isPresented: $showGlobalAdd) {
            AddFoodSheet(mealType: globalAddMeal, date: Date())
        }
        // Daily-reminder tap or its "Jetzt loggen" action → straight to logging.
        .onReceive(NotificationCenter.default.publisher(for: .gfOpenAddSheet)) { _ in
            UserDefaults.standard.removeObject(forKey: LogFoodShortcut.pendingKey)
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
            } else if url.host == "steps" {
                // Steps widget without data: Health is connected in Settings.
                selectedTab = 3
            } else if url.host == "home" {
                selectedTab = 0
            } else if url.host == "fasting" {
                // Fasting widget / Live Activity → the fasting timer.
                selectedTab = 0
                showFastingSheet = true
            }
        }
    }

    /// One pending widget water tap. KEEP IN SYNC with the struct of the same
    /// name in WaterIntent.swift (widget target) — shared JSON contract.
    private struct PendingWaterLog: Codable, Equatable {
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
        let inserted = pending.map { log in
            WaterEntry(
                amountMl: log.ml,
                date: Date(timeIntervalSince1970: log.timestamp)
            )
        }
        inserted.forEach { modelContext.insert($0) }
        do {
            try modelContext.save()
        } catch {
            // Keep the outbox for the next foreground pass. Remove only the
            // objects inserted here so a retry cannot duplicate them in memory.
            inserted.forEach { modelContext.delete($0) }
            return
        }
        // A widget tap may have arrived while the save was in progress. Clear
        // only the prefix that reached SwiftData and preserve newer taps.
        guard let latestData = defaults.data(forKey: "fuelWaterOutbox"),
              var latest = try? JSONDecoder().decode([PendingWaterLog].self, from: latestData),
              latest.starts(with: pending) else { return }
        latest.removeFirst(pending.count)
        if latest.isEmpty {
            defaults.removeObject(forKey: "fuelWaterOutbox")
        } else if let remaining = try? JSONEncoder().encode(latest) {
            defaults.set(remaining, forKey: "fuelWaterOutbox")
        }
    }

    /// Rebuilds the Sunday recap push from this week's data.
    private func scheduleWeeklyRecap() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? .distantPast
        let weighings = (try? modelContext.fetch(FetchDescriptor<WeightEntry>(
            predicate: #Predicate { $0.date >= cutoff }
        ))) ?? []
        let content = WeeklyRecap.make(
            entries: entries,
            weighings: weighings,
            goal: currentSettings.dailyCalorieGoal
        )
        Task { await WeeklyRecap.reschedule(content: content) }
    }

    /// "Essen loggen" via Siri on a cold launch posts before anyone listens;
    /// the intent leaves a flag behind that opens the sheet here instead.
    private func consumePendingOpenAdd() {
        guard UserDefaults.standard.bool(forKey: LogFoodShortcut.pendingKey) else { return }
        UserDefaults.standard.removeObject(forKey: LogFoodShortcut.pendingKey)
        guard !shouldShowOnboarding, !showGlobalAdd else { return }
        selectedTab = 0
        presentGlobalAdd()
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
        let cutoff = cal.date(byAdding: .day, value: -7, to: cal.startOfDay(for: Date())) ?? .distantPast
        let localWeights = (try? modelContext.fetch(FetchDescriptor<WeightEntry>(
            predicate: #Predicate { $0.date >= cutoff }
        ))) ?? []
        let imports = WeightEntryStore.healthKitImports(
            from: hkWeights,
            localDays: Set(localWeights.map { cal.startOfDay(for: $0.date) }),
            dismissed: DismissedHealthWeights()
        )
        for hkEntry in imports {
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
