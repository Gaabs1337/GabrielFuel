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
                    TimeRangePickerView(viewModel: viewModel)

                    if currentSettings.adaptiveModeEnabled {
                        AdjustmentHistoryView()
                            .padding()
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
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
            .navigationTitle("Statistiken")
            .sheet(isPresented: $showAddWeight) {
                AddWeightSheet()
            }
        }
    }
}
