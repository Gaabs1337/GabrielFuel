import SwiftUI
import SwiftData

// MARK: - Detail Routing

/// Pushed by NavigationLink from a `StatsTileGrid` tile. Each route renders a
/// focused detail surface composed of existing card components — the tile grid
/// is a launcher, the detail view is where you actually read the analytics.
///
/// Each detail owns its own TimeRange picker so a Gewicht-curious user can pick
/// 90T without spilling that choice onto the Kalorien view. AppStorage-backed
/// so the last-used range persists across navigations within and across
/// launches.
struct StatsDetailRouter: View {
    let route: StatsTileRoute

    var body: some View {
        switch route {
        case .kalorien:     KalorienDetailView()
        case .gewicht:      GewichtDetailView()
        case .makros:       MakrosDetailView()
        case .lebensmittel: LebensmittelDetailView()
        case .adherence:    AdherenceDetailView()
        case .adaptive:     AdaptiveDetailView()
        }
    }
}

// MARK: - Shared scaffolding

/// Detail-view chrome: tinted hero header, range picker, then the caller's
/// content. The tinted hero gives each detail visual identity matching the
/// StatsTileGrid tile that opened it — Kalorien detail wears the breakfast-
/// orange gradient, Gewicht wears teal, etc. — so tap-through feels visually
/// continuous instead of dumping the user onto a generic page.
private struct DetailScaffold<Content: View>: View {
    let title: String
    let tint: StatsTint
    @Binding var timeRange: TimeRange
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                tintedHero
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .background(tint.gradient)

                VStack(spacing: 14) {
                    Picker("Zeitraum", selection: $timeRange) {
                        ForEach(TimeRange.pickerCases, id: \.self) { range in
                            Text(range.rawValue).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 4)

                    content()
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                // 100pt clears the custom tab bar — NavigationStack-pushed
                // destinations don't inherit the bottom inset that
                // ContentView applies to the root tabs, so the last card
                // would otherwise scroll into the tab bar overlay.
                .padding(.bottom, 100)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var tintedHero: some View {
        VStack(spacing: 4) {
            Text("STATISTIK")
                .font(.appPill).tracking(1.5)
                .foregroundStyle(tint.labelColor)
            Text(title)
                .font(.appTitle)
                .foregroundStyle(Color.textPrimary)
        }
    }
}

private extension View {
    /// One-arg helper that wires entries + start/end dates filtered by the
    /// given TimeRange — every detail view needs the same filter logic and
    /// inlining it inflates the files.
    func detailEntries<R: RandomAccessCollection>(
        _ entries: R,
        in range: TimeRange
    ) -> [LogEntry] where R.Element == LogEntry {
        let s = DateHelper.startOfDay(StatsRangeHelper.startDate(for: range))
        let e = DateHelper.startOfDay(StatsRangeHelper.endDate(for: range))
        return entries.filter { $0.date >= s && $0.date <= e }
    }
}

/// Pulled out of StatsViewModel for static use inside the detail-view view
/// model bindings without instantiating an Observable. Always uses .now as
/// the "today" anchor — fine because details are short-lived.
enum StatsRangeHelper {
    static func startDate(for range: TimeRange) -> Date {
        switch range {
        case .week:    return DateHelper.addDays(-7, to: Date())
        case .month:   return DateHelper.addDays(-30, to: Date())
        case .quarter: return DateHelper.addDays(-90, to: Date())
        case .year:    return DateHelper.addDays(-365, to: Date())
        case .custom:  return DateHelper.addDays(-30, to: Date()) // unreachable from UI; keep safe default
        }
    }
    static func endDate(for range: TimeRange) -> Date { Date() }
}

// MARK: - Detail Views

private struct KalorienDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var settings: [UserSettings]
    @AppStorage("statsRange_kalorien") private var rangeRaw: String = TimeRange.month.rawValue

    private var range: Binding<TimeRange> {
        Binding(
            get: { TimeRange(rawValue: rangeRaw) ?? .month },
            set: { rangeRaw = $0.rawValue }
        )
    }

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        DetailScaffold(title: "Kalorien", tint: .kalorien, timeRange: range) {
            let r = range.wrappedValue
            let filtered = entries.filter { e in
                e.date >= DateHelper.startOfDay(StatsRangeHelper.startDate(for: r)) &&
                e.date <= DateHelper.startOfDay(StatsRangeHelper.endDate(for: r))
            }
            let viewModel: StatsViewModel = {
                let vm = StatsViewModel()
                vm.timeRange = r
                return vm
            }()

            CalorieChartView(
                stats: viewModel.dailyStats(from: filtered),
                goal: currentSettings.dailyCalorieGoal,
                viewModel: viewModel
            )

            BentoInsights(
                entries: entries,
                filteredEntries: filtered,
                stats: viewModel.dailyStats(from: filtered),
                goal: currentSettings.dailyCalorieGoal,
                viewModel: viewModel
            )

            WeekComparisonCard(
                allEntries: entries,
                currentStart: StatsRangeHelper.startDate(for: r),
                currentEnd: StatsRangeHelper.endDate(for: r)
            )
        }
    }
}

private struct GewichtDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var weights: [WeightEntry]
    @Query private var settings: [UserSettings]
    @State private var showAddWeight = false
    @AppStorage("statsRange_gewicht") private var rangeRaw: String = TimeRange.quarter.rawValue

    private var range: Binding<TimeRange> {
        Binding(
            get: { TimeRange(rawValue: rangeRaw) ?? .quarter },
            set: { rangeRaw = $0.rawValue }
        )
    }

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        DetailScaffold(title: "Gewicht", tint: .gewicht, timeRange: range) {
            let r = range.wrappedValue
            let filtered = weights.filter { e in
                e.date >= DateHelper.startOfDay(StatsRangeHelper.startDate(for: r)) &&
                e.date <= DateHelper.startOfDay(StatsRangeHelper.endDate(for: r))
            }
            WeightChartView(
                entries: filtered,
                onAddWeight: { showAddWeight = true }
            )

            if currentSettings.adaptiveModeEnabled {
                ForecastCardV2(settings: currentSettings)
            }

            GoalProgressCard(settings: currentSettings, allWeights: weights)
        }
        .sheet(isPresented: $showAddWeight) { AddWeightSheet() }
    }
}

private struct MakrosDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var settings: [UserSettings]
    @AppStorage("statsRange_makros") private var rangeRaw: String = TimeRange.month.rawValue

    private var range: Binding<TimeRange> {
        Binding(
            get: { TimeRange(rawValue: rangeRaw) ?? .month },
            set: { rangeRaw = $0.rawValue }
        )
    }

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        DetailScaffold(title: "Makros", tint: .makros, timeRange: range) {
            let r = range.wrappedValue
            let filtered = entries.filter { e in
                e.date >= DateHelper.startOfDay(StatsRangeHelper.startDate(for: r)) &&
                e.date <= DateHelper.startOfDay(StatsRangeHelper.endDate(for: r))
            }
            let viewModel: StatsViewModel = {
                let vm = StatsViewModel()
                vm.timeRange = r
                return vm
            }()

            MacroTrendView(
                stats: viewModel.dailyStats(from: filtered),
                proteinGoal: currentSettings.proteinGoal,
                carbsGoal: currentSettings.carbsGoal,
                fatGoal: currentSettings.fatGoal,
                viewModel: viewModel
            )

            MacroDistributionCard(
                entries: filtered,
                range: r,
                startDate: StatsRangeHelper.startDate(for: r),
                endDate: StatsRangeHelper.endDate(for: r)
            )
        }
    }
}

private struct LebensmittelDetailView: View {
    @Query private var entries: [LogEntry]
    @AppStorage("statsRange_lebensmittel") private var rangeRaw: String = TimeRange.month.rawValue

    private var range: Binding<TimeRange> {
        Binding(
            get: { TimeRange(rawValue: rangeRaw) ?? .month },
            set: { rangeRaw = $0.rawValue }
        )
    }

    var body: some View {
        DetailScaffold(title: "Lebensmittel", tint: .food, timeRange: range) {
            let r = range.wrappedValue
            let filtered = entries.filter { e in
                e.date >= DateHelper.startOfDay(StatsRangeHelper.startDate(for: r)) &&
                e.date <= DateHelper.startOfDay(StatsRangeHelper.endDate(for: r))
            }
            TopFoodsCard(entries: filtered)
            MealDistributionCard(entries: filtered)
            EatingTimePatternCard(entries: filtered)
        }
    }
}

private struct AdherenceDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var settings: [UserSettings]
    @AppStorage("statsRange_adherence") private var rangeRaw: String = TimeRange.month.rawValue

    private var range: Binding<TimeRange> {
        Binding(
            get: { TimeRange(rawValue: rangeRaw) ?? .month },
            set: { rangeRaw = $0.rawValue }
        )
    }

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        DetailScaffold(title: "Adhärenz", tint: .adherence, timeRange: range) {
            let r = range.wrappedValue
            let filtered = entries.filter { e in
                e.date >= DateHelper.startOfDay(StatsRangeHelper.startDate(for: r)) &&
                e.date <= DateHelper.startOfDay(StatsRangeHelper.endDate(for: r))
            }
            let viewModel: StatsViewModel = {
                let vm = StatsViewModel()
                vm.timeRange = r
                return vm
            }()

            AdherenceCard(
                entries: entries,
                startDate: StatsRangeHelper.startDate(for: r),
                endDate: StatsRangeHelper.endDate(for: r)
            )

            // The "im-Ziel" surface the user asked to merge in here. Heatmap
            // is goal-adherence-per-day; for year ranges the daily grid is
            // useless, hide it the same way the previous Kalorien-lane did.
            if r != .year {
                HeatmapCalendarCard(
                    entries: filtered,
                    goal: currentSettings.dailyCalorieGoal,
                    startDate: StatsRangeHelper.startDate(for: r),
                    endDate: StatsRangeHelper.endDate(for: r)
                )
            }

            BentoInsights(
                entries: entries,
                filteredEntries: filtered,
                stats: viewModel.dailyStats(from: filtered),
                goal: currentSettings.dailyCalorieGoal,
                viewModel: viewModel
            )
        }
    }
}

private struct AdaptiveDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var settings: [UserSettings]
    @AppStorage("statsRange_adaptive") private var rangeRaw: String = TimeRange.quarter.rawValue

    private var range: Binding<TimeRange> {
        Binding(
            get: { TimeRange(rawValue: rangeRaw) ?? .quarter },
            set: { rangeRaw = $0.rawValue }
        )
    }

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        DetailScaffold(title: "Adaptive", tint: .adaptive, timeRange: range) {
            let r = range.wrappedValue
            if currentSettings.adaptiveModeEnabled {
                TDEEHistoryCard(
                    startDate: StatsRangeHelper.startDate(for: r),
                    endDate: StatsRangeHelper.endDate(for: r)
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
}
