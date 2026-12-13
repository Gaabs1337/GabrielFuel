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

/// Detail-view chrome: a calm editorial header, range picker, then the caller's
/// content. Category colour remains inside the charts and metrics where it
/// carries meaning instead of tinting the entire navigation transition.
private struct DetailScaffold<Content: View>: View {
    let title: String
    let tint: StatsTint
    @Binding var timeRange: TimeRange
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                detailHeader
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 16)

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
                // Clears the floating Liquid Glass tab dock.
                .padding(.bottom, 112)
            }
        }
        .softScrollEdge()
        .background(Color.bgPrimary)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.appHero)
                .foregroundStyle(Color.textPrimary)
            HStack(spacing: 6) {
                Circle()
                    .fill(tint.base)
                    .frame(width: 5, height: 5)
                Text("Detailanalyse")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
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
        return entries.filter {
            DateHelper.isInDayRange($0.date,
                                    from: StatsRangeHelper.startDate(for: range),
                                    to: StatsRangeHelper.endDate(for: range))
        }
    }
}

/// Pulled out of StatsViewModel for static use inside the detail-view view
/// model bindings without instantiating an Observable. Always uses .now as
/// the "today" anchor — fine because details are short-lived.
enum StatsRangeHelper {
    static func startDate(for range: TimeRange) -> Date {
        guard let days = range.calendarDayCount else {
            return DateHelper.addDays(-29, to: Date()) // unreachable from UI; keep safe default
        }
        return DateHelper.addDays(-(days - 1), to: Date())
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
                DateHelper.isInDayRange(e.date, from: StatsRangeHelper.startDate(for: r), to: StatsRangeHelper.endDate(for: r))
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
                DateHelper.isInDayRange(e.date, from: StatsRangeHelper.startDate(for: r), to: StatsRangeHelper.endDate(for: r))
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

    init() {
        // TimeRange picker caps at 1 year (365 days); 370-day buffer keeps multi-year stores fast.
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -370,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _entries = Query(filter: #Predicate<LogEntry> { $0.date >= cutoff })
    }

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
                DateHelper.isInDayRange(e.date, from: StatsRangeHelper.startDate(for: r), to: StatsRangeHelper.endDate(for: r))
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

    init() {
        // TimeRange picker caps at 1 year (365 days); 370-day buffer keeps multi-year stores fast.
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -370,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _entries = Query(filter: #Predicate<LogEntry> { $0.date >= cutoff })
    }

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
                DateHelper.isInDayRange(e.date, from: StatsRangeHelper.startDate(for: r), to: StatsRangeHelper.endDate(for: r))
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
                DateHelper.isInDayRange(e.date, from: StatsRangeHelper.startDate(for: r), to: StatsRangeHelper.endDate(for: r))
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
    @Query private var entries: [LogEntry]
    @Query private var weights: [WeightEntry]
    @AppStorage("statsRange_adaptive") private var rangeRaw: String = TimeRange.quarter.rawValue

    init() {
        // computeWeeklyReview only inspects the last 14 days of logs; 30-day buffer avoids full-table scans.
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _entries = Query(filter: #Predicate<LogEntry> { $0.date >= cutoff })
    }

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
                WeeklyReviewCard(
                    review: AdaptiveAlgorithmService.computeWeeklyReview(
                        weighings: weights,
                        logs: entries,
                        calorieTarget: currentSettings.dailyCalorieGoal,
                        goalRateKgPerWeek: currentSettings.weeklyRateKg ?? 0
                    ),
                    healthSyncEnabled: currentSettings.healthKitSyncEnabled
                )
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

private struct WeeklyReviewCard: View {
    @EnvironmentObject private var workoutService: WorkoutService
    let review: WeeklyReviewSummary
    let healthSyncEnabled: Bool
    @State private var activity: PeriodWorkoutSummary?
    @State private var activityLoaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("DEINE WOCHE")
                    .font(.appPill)
                    .tracking(1.4)
                    .foregroundStyle(Color.seaGlass)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.seaGlass.opacity(review.confidence == .low ? 0.42 : 1))
                        .frame(width: 5, height: 5)
                    Text(review.confidence.displayName)
                        .font(.appPill)
                        .foregroundStyle(Color.textSecondary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(paceTitle)
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                Text(paceExplanation)
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .top, spacing: 0) {
                reviewMetric(
                    label: "TREND",
                    value: review.observedRateKgPerWeek.map(formatRate) ?? "—",
                    detail: "Ziel \(formatRate(review.goalRateKgPerWeek))"
                )
                reviewDivider
                reviewMetric(
                    label: "GEGESSEN",
                    value: review.averageCaloriesPerLoggedDay.map { "\(Int($0).formatted())" } ?? "—",
                    detail: "Ziel \(Int(review.calorieTarget).formatted()) kcal"
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("AKTIVITÄT")
                    .font(.appPill)
                    .tracking(0.9)
                    .foregroundStyle(Color.textTertiary)
                Text(activityText)
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
            }

            HStack(spacing: 8) {
                coverageLabel(icon: "fork.knife", text: "Logging \(review.logDays)/7")
                coverageLabel(icon: "scalemass", text: "Gewicht \(review.weighInDays)/7")
            }

            Text("Gewicht, Aufnahme und Training werden gemeinsam gezeigt. Aktivität ist Kontext – GabrielFuel behauptet daraus keine einzelne Ursache.")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .premiumCard()
        .task(id: healthSyncEnabled) {
            guard healthSyncEnabled else {
                activity = nil
                activityLoaded = true
                return
            }
            activityLoaded = false
            let result = await workoutService.workoutSummary(
                from: DateHelper.addDays(-6, to: Date()),
                through: Date()
            )
            activity = result
            activityLoaded = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.weeklyReview")
    }

    private var paceTitle: String {
        switch review.pace {
        case .onTrack: return "Im geplanten Korridor"
        case .fasterThanPlanned: return "Schneller als geplant"
        case .slowerThanPlanned: return "Ruhiger als geplant"
        case .oppositeDirection: return "Trend läuft gegen das Ziel"
        case .maintaining: return "Gewicht stabil gehalten"
        case .insufficientWeightData: return "Noch keine belastbare Einordnung"
        }
    }

    private var paceExplanation: String {
        switch review.pace {
        case .onTrack:
            return "Dein siebentägiger Gewichtstrend liegt nahe an deinem eingestellten Tempo."
        case .fasterThanPlanned:
            return "Dein Gewicht bewegt sich schneller als vorgesehen. Der nächste Check-in reagiert gedämpft statt abrupt."
        case .slowerThanPlanned:
            return "Dein Gewicht bewegt sich langsamer als vorgesehen. Eine einzelne Woche löst keine harte Korrektur aus."
        case .oppositeDirection:
            return "Der aktuelle Trend zeigt in die andere Richtung. Datenabdeckung und die nächsten Messungen entscheiden über eine Anpassung."
        case .maintaining:
            return "Die Veränderung liegt innerhalb des Haltebereichs von ±0,10 kg pro Woche."
        case .insufficientWeightData:
            return "Für einen Wochenvergleich fehlt ein vollständiger, aktueller Gewichtstrend. Die übrigen Daten bleiben sichtbar."
        }
    }

    private var activityText: String {
        guard healthSyncEnabled else { return "Apple Health nicht verbunden" }
        guard activityLoaded else { return "Aktivitätsdaten werden geladen …" }
        guard let activity, activity.workoutCount > 0 else { return "Keine Workouts in dieser Woche erfasst" }
        let noun = activity.workoutCount == 1 ? "Workout" : "Workouts"
        let dayNoun = activity.activeDays == 1 ? "Tag" : "Tagen"
        return "\(activity.workoutCount) \(noun) · \(Int(activity.totalKcal).formatted()) kcal an \(activity.activeDays) \(dayNoun)"
    }

    private func reviewMetric(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.appPill)
                .tracking(0.9)
                .foregroundStyle(Color.textTertiary)
            Text(value)
                .font(.appNumericLg)
                .foregroundStyle(Color.textPrimary)
                .monospacedDigit()
            Text(detail)
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reviewDivider: some View {
        Rectangle()
            .fill(Color.themeBorder)
            .frame(width: 0.5, height: 58)
            .padding(.horizontal, 12)
    }

    private func coverageLabel(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.appCaption)
            .foregroundStyle(Color.textSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.seaGlass.opacity(0.09)))
    }

    private func formatRate(_ rate: Double) -> String {
        String(format: "%+.2f kg/W", rate)
    }
}
