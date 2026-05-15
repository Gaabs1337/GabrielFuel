import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query private var entries: [LogEntry]
    @Query private var weightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]
    @State private var viewModel = StatsViewModel()
    @State private var showAddWeight = false

    private var currentSettings: UserSettings { settings.first ?? UserSettings() }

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

                    if currentSettings.adaptiveModeEnabled {
                        AdjustmentHistoryView()
                            .padding()
                            .premiumCard()
                    }

                    CalorieChartView(
                        stats: viewModel.dailyStats(from: filteredEntries),
                        goal: currentSettings.dailyCalorieGoal,
                        viewModel: viewModel
                    )

                    MacroTrendView(
                        stats: viewModel.dailyStats(from: filteredEntries),
                        proteinGoal: currentSettings.proteinGoal,
                        carbsGoal: currentSettings.carbsGoal,
                        fatGoal: currentSettings.fatGoal,
                        viewModel: viewModel
                    )

                    WeightChartView(
                        entries: filteredWeights,
                        onAddWeight: { showAddWeight = true }
                    )

                    InsightsView(
                        entries: entries,
                        filteredEntries: filteredEntries,
                        stats: viewModel.dailyStats(from: filteredEntries),
                        goal: currentSettings.dailyCalorieGoal,
                        viewModel: viewModel
                    )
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
