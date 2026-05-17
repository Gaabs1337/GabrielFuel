import SwiftUI
import SwiftData

/// Stats tab — Wave-3 category redesign.
///
/// Layout:
///   Hero header → TimeRangePicker → StatsCategoryPicker → category-specific cards
///
/// Replaces the long single-scroll of cards from the previous bento redesign.
/// Each category owns a focused subset of the analytics so the page never feels
/// like a wall of data — pick the lane, then drill in.
struct StatsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var weightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]
    @State private var viewModel = StatsViewModel()
    @State private var showAddWeight = false
    @State private var category: StatsCategory = .kalorien

    // Audit fix I-1: use the ensured-rooted helper so first-launch mutations persist
    // instead of writing to an orphan UserSettings instance.
    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    private var filteredEntries: [LogEntry] {
        entries.filter { $0.date >= DateHelper.startOfDay(viewModel.startDate) && $0.date <= DateHelper.startOfDay(viewModel.endDate) }
    }
    private var filteredWeights: [WeightEntry] {
        weightEntries.filter { $0.date >= DateHelper.startOfDay(viewModel.startDate) && $0.date <= DateHelper.startOfDay(viewModel.endDate) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    hero
                    TimeRangePickerView(viewModel: viewModel)
                    StatsCategoryPicker(
                        selected: $category,
                        adaptiveModeEnabled: currentSettings.adaptiveModeEnabled
                    )

                    Group {
                        switch category {
                        case .kalorien:     kalorienSection
                        case .makros:       makrosSection
                        case .gewicht:      gewichtSection
                        case .lebensmittel: lebensmittelSection
                        case .adaptive:     adaptiveSection
                        }
                    }
                    .transition(.opacity)
                    .id(category)
                }
                .padding(.horizontal)
                .padding(.bottom, 16)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
            .sheet(isPresented: $showAddWeight) {
                AddWeightSheet()
            }
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 4) {
            Text("STATISTIKEN")
                .font(.appPill).tracking(1.5)
                .foregroundStyle(Color.seaGlass)
            Text("Verlauf")
                .font(.appHero)
                .foregroundStyle(Color.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    // MARK: - Kalorien

    @ViewBuilder
    private var kalorienSection: some View {
        CalorieChartView(
            stats: viewModel.dailyStats(from: filteredEntries),
            goal: currentSettings.dailyCalorieGoal,
            viewModel: viewModel
        )

        BentoInsights(
            entries: entries,
            filteredEntries: filteredEntries,
            stats: viewModel.dailyStats(from: filteredEntries),
            goal: currentSettings.dailyCalorieGoal,
            viewModel: viewModel
        )

        WeekComparisonCard(
            allEntries: entries,
            currentStart: viewModel.startDate,
            currentEnd: viewModel.endDate
        )

        AdherenceCard(
            entries: entries,
            startDate: viewModel.startDate,
            endDate: viewModel.endDate
        )

        // Phase D: heatmap is a per-day cell grid; at 1-year it would either
        // become microscopic or balloon to 53 rows. Hide it on year ranges so
        // we don't paint an unreadable card.
        if viewModel.timeRange != .year {
            HeatmapCalendarCard(
                entries: filteredEntries,
                goal: currentSettings.dailyCalorieGoal,
                startDate: viewModel.startDate,
                endDate: viewModel.endDate
            )
        }
    }

    // MARK: - Makros

    @ViewBuilder
    private var makrosSection: some View {
        MacroTrendView(
            stats: viewModel.dailyStats(from: filteredEntries),
            proteinGoal: currentSettings.proteinGoal,
            carbsGoal: currentSettings.carbsGoal,
            fatGoal: currentSettings.fatGoal,
            viewModel: viewModel
        )

        // Time-bucketed macro split — replaces the static MacroBarView arcs on
        // this surface. Resolution adapts to TimeRange via ChartResolution.coarse().
        MacroDistributionCard(
            entries: filteredEntries,
            range: viewModel.timeRange,
            startDate: viewModel.startDate,
            endDate: viewModel.endDate
        )
    }

    // MARK: - Gewicht

    @ViewBuilder
    private var gewichtSection: some View {
        WeightChartView(
            entries: filteredWeights,
            onAddWeight: { showAddWeight = true }
        )

        if currentSettings.adaptiveModeEnabled {
            // Forecast lives here, not on Home — the projection is analytical,
            // and Home should stay focused on the current day's logging.
            ForecastCardV2(settings: currentSettings)
        }

        GoalProgressCard(
            settings: currentSettings,
            allWeights: weightEntries
        )
    }

    // MARK: - Lebensmittel

    @ViewBuilder
    private var lebensmittelSection: some View {
        TopFoodsCard(entries: filteredEntries)
        MealDistributionCard(entries: filteredEntries)
        EatingTimePatternCard(entries: filteredEntries)
    }

    // MARK: - Adaptive

    @ViewBuilder
    private var adaptiveSection: some View {
        if currentSettings.adaptiveModeEnabled {
            TDEEHistoryCard(
                startDate: viewModel.startDate,
                endDate: viewModel.endDate
            )

            AdjustmentHistoryView()
                .padding()
                .premiumCard()
        } else {
            Text("Adaptiver Modus ist nicht aktiv.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        }
    }
}
