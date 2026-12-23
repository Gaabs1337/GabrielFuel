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
    @EnvironmentObject private var workoutService: WorkoutService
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

    private enum ContentSheet: Identifiable {
        case addFood(MealType)
        case fasting(lastMealAt: Date?)

        var id: String {
            switch self {
            case .addFood(let meal): return "addFood.\(meal.rawValue)"
            case .fasting: return "fasting"
            }
        }
    }

    @State private var selectedTab: Int = 0
    /// Tabs mounted on first visit and kept alive so switching tabs preserves
    /// selectedDate, scroll position, navigation paths, and pending undo tasks.
    @State private var loadedTabs: Set<Int> = [0]
    /// Unified modal route for the centre "+" FAB, notification taps, and widget deep links.
    @State private var activeSheet: ContentSheet?
    /// A day the stats sheet asked Home to show; Home clears it once applied.
    @State private var requestedHomeDate: Date?
    @State private var isImportingHealthKitWeights = false

    private var isGlobalAddPresented: Bool {
        if case .addFood = activeSheet { return true }
        return false
    }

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
            consumePendingRoutes()
            BackupService.runAutomaticBackupIfDue(context: modelContext)
            await importHealthKitWeights()
        }
        .onChange(of: selectedTab) { _, tab in
            loadedTabs.insert(tab)
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-import on every foreground pass so weights logged on the watch /
            // in Health while the app was backgrounded show up without a relaunch,
            // and widget water taps reconcile into SwiftData.
            if phase == .background {
                scheduleWeeklyRecap()
                WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings.first)
            }
            if phase == .active {
                FastingStore.shared.syncSideEffects()
                workoutService.invalidateSummaryCache()
                scheduleWeeklyRecap()
                drainWaterOutbox()
                consumePendingRoutes()
                if currentSettings.healthKitSyncEnabled { StepWidgetSync.shared.refresh() }
                Task { await importHealthKitWeights() }
            }
        }
    }

    private var mainApp: some View {
        // Full-bleed ZStack so every tab's ScrollView/Form glides smoothly behind
        // the translucent Liquid Glass dock. Each tab reserves ~110 pt bottom
        // scroll clearance so the final card/button always scrolls cleanly above
        // the floating capsule.
        ZStack(alignment: .bottom) {
            ZStack {
                tabSlot(0) { HomeView() }
                tabSlot(1) { StatsView() }
                tabSlot(2) { RezepteView() }
                tabSlot(3) { SettingsView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.bgPrimary)
            .zIndex(0)

            // Re-created per tab: on iOS 26/27 SwiftUI otherwise skips
            // re-evaluating `CustomTabBar.body` when `selectedTab` changes,
            // freezing the active highlight on the launch tab.
            CustomTabBar(selectedTab: $selectedTab) {
                presentGlobalAdd()
            }
            .id(selectedTab)
            .zIndex(2)
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Home holds its log moment (ring pop, goal celebration) until this closes.
        .environment(\.globalAddSheetPresented, isGlobalAddPresented)
        .environment(\.homeDateRequest, $requestedHomeDate)
        .onChange(of: settings.first?.useKilojoules ?? false, initial: true) { _, useKJ in
            guard Energy.useKJ != useKJ else { return }
            Energy.useKJ = useKJ
            WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings.first)
        }
        .onReceive(NotificationCenter.default.publisher(for: .gfOpenStats)) { _ in
            UserDefaults.standard.removeObject(forKey: NotificationResponder.pendingOpenStatsKey)
            selectedTab = 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .gfOpenHome)) { _ in
            UserDefaults.standard.removeObject(forKey: NotificationResponder.pendingOpenHomeKey)
            selectedTab = 0
        }
        .onReceive(NotificationCenter.default.publisher(for: .gfRefreshWeeklyRecap)) { _ in
            scheduleWeeklyRecap()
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
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .addFood(let meal):
                AddFoodSheet(mealType: meal, date: Date())
            case .fasting(let lastMealAt):
                FastingSheet(lastMealAt: lastMealAt)
            }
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
                activeSheet = .fasting(lastMealAt: fetchLastMealAt())
            }
        }
    }

    @ViewBuilder
    private func tabSlot<Content: View>(_ index: Int, @ViewBuilder content: () -> Content) -> some View {
        if loadedTabs.contains(index) || selectedTab == index {
            let isSelected = selectedTab == index
            content()
                .opacity(isSelected ? 1 : 0)
                .allowsHitTesting(isSelected)
                .accessibilityHidden(!isSelected)
                .zIndex(isSelected ? 1 : 0)
        }
    }

    /// Queries the most recent real meal (≥ 50 kcal) logged within the last 24h
    /// for today or yesterday. Uses `modelContext` directly instead of ContentView's
    /// `fetchLimit = 1` onboarding check query.
    private func fetchLastMealAt(now: Date = Date()) -> Date? {
        let cal = Calendar.current
        let createdCutoff = now.addingTimeInterval(-86_400)
        let yesterdayStart = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now)) ?? createdCutoff
        let recent = (try? modelContext.fetch(FetchDescriptor<LogEntry>(
            predicate: #Predicate { $0.date >= yesterdayStart && $0.createdAt >= createdCutoff }
        ))) ?? []
        return recent
            .filter { $0.calories >= FastingStore.breakingKcal }
            .map(\.createdAt)
            .max()
    }

    /// Moves water logged via the interactive widget or Siri (atomic file-based
    /// App-Group outbox, plus any legacy UserDefaults entries) into SwiftData.
    private func drainWaterOutbox() {
        let batch = WaterOutboxStore.shared.readPending()
        guard !batch.entries.isEmpty else { return }
        let inserted = batch.entries.map { log in
            WaterEntry(
                amountMl: log.ml,
                date: Date(timeIntervalSince1970: log.timestamp)
            )
        }
        inserted.forEach { modelContext.insert($0) }
        do {
            try modelContext.save()
        } catch {
            // Keep the outbox intact for the next foreground pass. Remove only the
            // objects inserted here so a retry cannot duplicate them in memory.
            inserted.forEach { modelContext.delete($0) }
            return
        }
        WaterOutboxStore.shared.removeCommitted(batch)
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings.first)
    }

    /// Rebuilds the Sunday recap push from this week's data.
    private func scheduleWeeklyRecap() {
        let now = Date()
        var cal = Calendar.current
        cal.firstWeekday = 2
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start
            ?? cal.date(byAdding: .day, value: -7, to: cal.startOfDay(for: now))
            ?? .distantPast
        let weekEntries = (try? modelContext.fetch(FetchDescriptor<LogEntry>(
            predicate: #Predicate { $0.date >= weekStart }
        ))) ?? []
        let weightCutoff = cal.date(byAdding: .day, value: -30, to: now) ?? .distantPast
        let weighings = (try? modelContext.fetch(FetchDescriptor<WeightEntry>(
            predicate: #Predicate { $0.date >= weightCutoff }
        ))) ?? []
        let content = WeeklyRecap.make(
            entries: weekEntries,
            weighings: weighings,
            goal: currentSettings.dailyCalorieGoal,
            useKJ: currentSettings.useKilojoules,
            now: now,
            calendar: cal
        )
        Task { await WeeklyRecap.reschedule(content: content, now: now) }
    }

    /// Siri or notification taps on a cold launch can fire before SwiftUI attaches
    /// `.onReceive`; they leave a pending flag in UserDefaults consumed here.
    private func consumePendingRoutes() {
        guard !shouldShowOnboarding else { return }
        if UserDefaults.standard.bool(forKey: LogFoodShortcut.pendingKey) {
            UserDefaults.standard.removeObject(forKey: LogFoodShortcut.pendingKey)
            if !isGlobalAddPresented {
                selectedTab = 0
                presentGlobalAdd()
            }
            return
        }
        if UserDefaults.standard.bool(forKey: NotificationResponder.pendingOpenStatsKey) {
            UserDefaults.standard.removeObject(forKey: NotificationResponder.pendingOpenStatsKey)
            selectedTab = 1
            return
        }
        if UserDefaults.standard.bool(forKey: NotificationResponder.pendingOpenHomeKey) {
            UserDefaults.standard.removeObject(forKey: NotificationResponder.pendingOpenHomeKey)
            selectedTab = 0
        }
    }

    private func presentGlobalAdd() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        activeSheet = .addFood(MealType.suggestedForCurrentTime())
    }

    /// Imports body-mass samples written by OTHER apps into the local store.
    /// One entry per day: only days without a local entry are imported, and the
    /// newest HK sample wins when a day has several (morning + evening weigh-in
    /// previously created duplicate rows for the same day).
    private func importHealthKitWeights() async {
        guard !isImportingHealthKitWeights else { return }
        guard settings.first?.healthKitSyncEnabled == true else { return }
        isImportingHealthKitWeights = true
        defer { isImportingHealthKitWeights = false }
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
    /// nondeterministically. Keep the most customized row (never blindly `all[0]`).
    private func dedupeSettingsIfNeeded() {
        let all = (try? modelContext.fetch(FetchDescriptor<UserSettings>())) ?? []
        guard all.count > 1 else { return }
        let keeper = all.max(by: { Self.customizationScore($0) < Self.customizationScore($1) }) ?? all[0]
        for surplus in all where surplus !== keeper {
            modelContext.delete(surplus)
        }
        try? modelContext.save()
    }

    private static func customizationScore(_ s: UserSettings) -> Int {
        var score = 0
        if s.hasSeenOnboarding { score += 10 }
        if s.adaptiveModeEnabled { score += 5 }
        if s.healthKitSyncEnabled { score += 4 }
        if s.dailyCalorieGoal != 2000 { score += 3 }
        if s.proteinGoal != nil || s.carbsGoal != nil || s.fatGoal != nil { score += 2 }
        if s.dailyWaterGoalMl != 2000 { score += 1 }
        if s.useKilojoules { score += 1 }
        if s.targetWeightKg != nil || s.initialTDEE != nil { score += 2 }
        return score
    }
}
