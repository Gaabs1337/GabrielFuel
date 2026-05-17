import SwiftUI
import SwiftData

/// Stats tab — bento redesign (Stage 10C).
///
/// Layout:
///   Hero header → TimeRangePicker → ChartSelector (segmented) →
///   Active chart (swapped by selector) → 2x2 BentoInsights →
///   Adaptive-history (conditional)
///
/// The single active chart + bento grid replaces the old long vertical scroll
/// that stacked three full-width charts plus a multi-card Insights panel.
struct StatsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var weightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]
    @State private var viewModel = StatsViewModel()
    @State private var showAddWeight = false
    @State private var chartMode: StatsChartMode = .calories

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
                    // Hero header — replaces the system .navigationTitle so the
                    // page identity stays consistent with the rest of the app.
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

                    TimeRangePickerView(viewModel: viewModel)

                    ChartSelector(selected: $chartMode)

                    // Active chart — only one is rendered at a time. `.id(chartMode)`
                    // forces a fresh view tree per mode so the opacity transition
                    // plays cleanly when the user swaps segments.
                    Group {
                        switch chartMode {
                        case .calories:
                            CalorieChartView(
                                stats: viewModel.dailyStats(from: filteredEntries),
                                goal: currentSettings.dailyCalorieGoal,
                                viewModel: viewModel
                            )
                        case .macros:
                            MacroTrendView(
                                stats: viewModel.dailyStats(from: filteredEntries),
                                proteinGoal: currentSettings.proteinGoal,
                                carbsGoal: currentSettings.carbsGoal,
                                fatGoal: currentSettings.fatGoal,
                                viewModel: viewModel
                            )
                        case .weight:
                            WeightChartView(
                                entries: filteredWeights,
                                onAddWeight: { showAddWeight = true }
                            )
                        }
                    }
                    .transition(.opacity)
                    .id(chartMode)

                    BentoInsights(
                        entries: entries,
                        filteredEntries: filteredEntries,
                        stats: viewModel.dailyStats(from: filteredEntries),
                        goal: currentSettings.dailyCalorieGoal,
                        viewModel: viewModel
                    )

                    // Macro arcs + energy-% breakdown for the selected period.
                    // Lives here (not on Home) because the % distribution is
                    // analytical, not actionable — it tells you "you ate 35%
                    // carbs this week", which is a stats insight rather than
                    // something you adjust during a single logging session.
                    MacroBarView(
                        entries: filteredEntries,
                        proteinGoal: currentSettings.proteinGoal,
                        carbsGoal: currentSettings.carbsGoal,
                        fatGoal: currentSettings.fatGoal
                    )

                    // Phase 3A period-level analytics. Order is "what did I eat"
                    // (Top foods) → "when did I eat it" (meal split) →
                    // "how did this period compare" (delta) → "did I stick with
                    // it" (adherence). All four read the same time-range filter.
                    TopFoodsCard(entries: filteredEntries)

                    MealDistributionCard(entries: filteredEntries)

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

                    // Phase 3B visual / adaptive-mode insights.
                    HeatmapCalendarCard(
                        entries: filteredEntries,
                        goal: currentSettings.dailyCalorieGoal,
                        startDate: viewModel.startDate,
                        endDate: viewModel.endDate
                    )

                    if currentSettings.adaptiveModeEnabled {
                        TDEEHistoryCard(
                            startDate: viewModel.startDate,
                            endDate: viewModel.endDate
                        )
                    }

                    if currentSettings.adaptiveModeEnabled {
                        AdjustmentHistoryView()
                            .padding()
                            .premiumCard()
                    }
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
}
