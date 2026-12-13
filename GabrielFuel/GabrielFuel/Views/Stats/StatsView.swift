import SwiftUI
import SwiftData

/// Stats tab — Wave-3 tile-grid redesign (Yazio-style).
///
/// Layout:
///   Hero header → hero insight (single most notable fact) → 2-column tile grid
///   → tap any tile to push detail
///
/// Each tile shows a single headline value answering the most-likely "what's
/// my state right now" question for its category. Drill-down via NavigationLink
/// to a focused detail view with its own TimeRange picker and the deeper cards.
struct StatsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var weightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    /// The day opened from a ring, chart bar, heatmap cell or weigh-in.
    @State private var dayRoute: StatsDayRoute?
    /// Bumped on foreground / midnight rollover so date-relative tiles & rings refresh.
    @State private var dayTick = 0

    var body: some View {
        let _ = dayTick
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Statistiken")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                        Text("Dein Verlauf auf einen Blick")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
                    .padding(.bottom, 2)

                    StatsWeekHero(
                        entries: entries,
                        goal: currentSettings.dailyCalorieGoal,
                        insight: StatsHeroInsight.compute(
                            entries: entries,
                            weights: weightEntries,
                            checkins: checkins,
                            settings: currentSettings
                        )
                    )

                    StatsTileGrid(
                        entries: entries,
                        weights: weightEntries,
                        settings: currentSettings
                    )
                }
                .padding(.horizontal, 16)
                // The scroll view ends at the tab bar; clear the FAB above it.
                .padding(.bottom, 28)
            }
            .softScrollEdge()
            .background(Color.bgPrimary)
            .navigationDestination(for: StatsTileRoute.self) { route in
                StatsDetailRouter(route: route)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
        }
        .refreshesOnDayChange { dayTick &+= 1 }
        .environment(\.openStatsDay, OpenStatsDayAction { date in dayRoute = StatsDayRoute(date: date) })
        .sheet(item: $dayRoute) { route in
            StatsDaySheet(date: route.date)
        }
    }
}

// MARK: - Hero insight

/// The single most notable fact right now, picked by priority:
/// adaptive adjustment this week → trend-weight movement → logging streak →
/// 7-day average. Answers "what changed?" before the user scans any tile.
struct StatsHeroInsight: Equatable {
    let icon: String
    let headline: String
    let context: String

    static func compute(
        entries: [LogEntry],
        weights: [WeightEntry],
        checkins: [WeeklyCheckin],
        settings: UserSettings
    ) -> StatsHeroInsight? {
        let cal = Calendar.current

        let useKJ = settings.useKilojoules
        let unit = NutritionCalculator.energyUnit(useKJ: useKJ)

        // 1. Fresh adaptive adjustment (applied/edited within the last 8 days).
        if settings.adaptiveModeEnabled,
           let latest = checkins.first(where: { $0.status == .applied || $0.status == .edited }),
           let applied = latest.appliedTarget,
           cal.dateComponents([.day], from: latest.date, to: Date()).day ?? 99 <= 8 {
            let delta = NutritionCalculator.displayEnergy(applied - latest.oldTarget, useKJ: useKJ)
            if delta != 0 {
                return StatsHeroInsight(
                    icon: delta > 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill",
                    headline: "Ziel angepasst: \(delta > 0 ? "+" : "")\(delta) \(unit)",
                    context: "Adaptiver Check-in — neues Tagesziel \(NutritionCalculator.formatGroupedCalories(applied, useKJ: useKJ))."
                )
            }
        }

        // 2. Recent trend-weight movement over the last 7 days (needs ≥5 weighings and a recent weigh-in).
        let trend = TrendWeightCalculator.computeTrend(weighings: weights)
        if let last = trend.last,
           (cal.dateComponents([.day], from: cal.startOfDay(for: last.date), to: cal.startOfDay(for: Date())).day ?? 99) <= 7,
           let change = TrendWeightCalculator.trendChange(overDays: 7, in: trend),
           abs(change) >= 0.1 {
            let formatted = String(format: "%+.1f kg", change).replacingOccurrences(of: ".", with: ",")
            return StatsHeroInsight(
                icon: "chart.line.uptrend.xyaxis",
                headline: "Trendgewicht \(formatted)",
                context: "Veränderung der letzten 7 Tage — Tagesschwankungen geglättet."
            )
        }

        // 3. Logging streak (≥3 consecutive days incl. today or yesterday).
        let loggedDays = Set(entries.map { cal.startOfDay(for: $0.date) })
        var streak = 0
        var cursor = cal.startOfDay(for: Date())
        if !loggedDays.contains(cursor) {
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        while loggedDays.contains(cursor) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        if streak >= 3 {
            return StatsHeroInsight(
                icon: "flame.fill",
                headline: "\(streak) Tage am Stück geloggt",
                context: "Konstanz schlägt Perfektion — genau so füttert man den Algorithmus."
            )
        }

        // 4. Fallback: 7-day average vs goal.
        let weekStart = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date())) ?? Date()
        let recent = entries.filter { $0.date >= weekStart }
        let daysWithData = Set(recent.map { cal.startOfDay(for: $0.date) }).count
        guard daysWithData >= 2 else { return nil }
        let avg = NutritionCalculator.totalCalories(from: recent) / Double(daysWithData)
        let goal = settings.dailyCalorieGoal
        let context = goal > 0
            ? "Ziel: \(NutritionCalculator.formatGroupedCalories(goal, useKJ: useKJ)) — Ø über \(daysWithData) geloggte Tage."
            : "Ø über \(daysWithData) geloggte Tage."
        return StatsHeroInsight(
            icon: "gauge.with.needle",
            headline: "Ø \(NutritionCalculator.formatGroupedCalories(avg, useKJ: useKJ)) pro Tag",
            context: context
        )
    }
}

struct StatsHeroInsightCard: View {
    let insight: StatsHeroInsight

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: insight.icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.seaGlass)
                .frame(width: 44, height: 44)
                .background(Color.seaGlass.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(insight.headline)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Text(insight.context)
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(Color.bgSecondary.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.22), lineWidth: 0.5)
                )
        )
    }
}

// MARK: - Week hero

/// Premium header for the Stats tab: this week's seven days as mini rings
/// (filled by kcal vs goal, ✓ when the day landed in the goal window), the
/// week's average and the single most notable insight underneath.
struct StatsWeekHero: View {
    let entries: [LogEntry]
    let goal: Double
    let insight: StatsHeroInsight?
    @Environment(\.openStatsDay) private var openStatsDay

    private struct Day: Identifiable {
        let id: Date
        let label: String
        let kcal: Double?
        let isToday: Bool
        let isFuture: Bool
    }

    private var days: [Day] {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        let today = cal.startOfDay(for: Date())
        let weekStart = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let perDay = Dictionary(grouping: entries) { cal.startOfDay(for: $0.date) }
        let labels = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
        return (0..<7).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset, to: weekStart) else { return nil }
            let kcal = perDay[day].map { $0.reduce(0) { $0 + $1.calories } }
            return Day(id: day, label: labels[offset], kcal: kcal, isToday: day == today, isFuture: day > today)
        }
    }

    private func inGoal(_ kcal: Double) -> Bool {
        DayGoalWindow.contains(kcal: kcal, goal: goal)
    }

    var body: some View {
        let days = days
        let logged = days.compactMap(\.kcal)
        let average = logged.isEmpty ? 0 : logged.reduce(0, +) / Double(logged.count)
        let hits = logged.filter(inGoal).count

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("DIESE WOCHE")
                    .font(.appPill)
                    .tracking(1.15)
                    .foregroundStyle(Color.seaGlass)
                Spacer()
                if goal > 0 && !logged.isEmpty {
                    Text("\(hits)/\(logged.count) im Ziel")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
            }

            HStack(spacing: 0) {
                ForEach(days) { day in
                    Button {
                        guard !day.isFuture else { return }
                        openStatsDay?(day.id)
                    } label: {
                    VStack(spacing: 6) {
                        DayRing(
                            fraction: goal > 0 ? (day.kcal ?? 0) / goal : 0,
                            hit: day.kcal.map(inGoal) ?? false,
                            isFuture: day.isFuture,
                            isToday: day.isToday
                        )
                        Text(day.label)
                            .font(.system(size: 11, weight: day.isToday ? .heavy : .semibold, design: .rounded))
                            .foregroundStyle(day.isToday ? Color.textPrimary : Color.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    }
                    .buttonStyle(PremiumPressStyle())
                    .disabled(day.isFuture)
                    .accessibilityLabel("\(day.label): \(day.kcal.map { "\(Int($0)) Kilokalorien" } ?? "nichts geloggt")")
                    .accessibilityHint("Zeigt den Tag")
                    .accessibilityIdentifier("stats.day.\(day.label)")
                }
            }

            if !logged.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Int(average.rounded()).formatted())
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.textPrimary)
                        .monospacedDigit()
                    Text("Ø kcal / Tag")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                    Spacer(minLength: 0)
                    if goal > 0 {
                        let diff = Int((average - goal).rounded())
                        Text(diff <= 0 ? "\((-diff).formatted()) unter Ziel" : "\(diff.formatted()) über Ziel")
                            .font(.appCaption.weight(.bold))
                            .foregroundStyle(diff <= 0 ? Color.seaGlass : Color.orange)
                    }
                }
            }

            if let insight {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: insight.icon)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.seaGlass)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.seaGlass.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(insight.headline)
                            .font(.appBody.weight(.bold))
                            .foregroundStyle(Color.textPrimary)
                        Text(insight.context)
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.themeBorder.opacity(0.25)).frame(height: 0.5).offset(y: -9)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                .fill(RadialGradient(
                    colors: [Color.seaGlass.opacity(0.12), Color.bgSecondary.opacity(0)],
                    center: UnitPoint(x: 0.5, y: 0.1), startRadius: 10, endRadius: 260
                ))
                .background(RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous).fill(Color.bgSecondary))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.28), lineWidth: 0.5)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.weekHero")
    }
}

/// One day of the week hero.
private struct DayRing: View {
    let fraction: Double
    let hit: Bool
    let isFuture: Bool
    let isToday: Bool

    private var tint: Color { fraction > DayGoalWindow.upper ? .orange : .seaGlass }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.textTertiary.opacity(isFuture ? 0.12 : 0.22), lineWidth: 4)
            if !isFuture && fraction > 0 {
                Circle()
                    .trim(from: 0, to: min(fraction, 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tint.opacity(hit ? 0.7 : 0.3), radius: hit ? 5 : 2)
            }
            if hit {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(Color.seaGlass)
            } else if isToday {
                Circle().fill(Color.textPrimary).frame(width: 5, height: 5)
            }
        }
        .frame(width: 34, height: 34)
        .overlay {
            if isToday {
                Circle().strokeBorder(Color.textPrimary.opacity(0.35), lineWidth: 1).padding(-5)
            }
        }
    }
}

// MARK: - Day drill-down

/// Equatable action wrapper for opening the Stats day sheet via Environment
/// without triggering SwiftUI's non-comparable closure `@Entry` invalidation warning.
struct OpenStatsDayAction: Equatable {
    private let handler: (Date) -> Void

    init(_ handler: @escaping (Date) -> Void) {
        self.handler = handler
    }

    func callAsFunction(_ date: Date) {
        handler(date)
    }

    static func == (lhs: OpenStatsDayAction, rhs: OpenStatsDayAction) -> Bool { true }
}

extension EnvironmentValues {
    /// Opens the day sheet for a date; set by StatsView, used by every stats surface.
    @Entry var openStatsDay: OpenStatsDayAction? = nil
    /// A day Home should jump to (set from the stats day sheet), consumed by Home.
    @Entry var homeDateRequest: Binding<Date?> = .constant(nil)
}

struct StatsDayRoute: Identifiable {
    let date: Date
    var id: Date { date }
}

extension Notification.Name {
    /// Posted with a `Date` object: switch to Home and show that day.
    static let gfOpenDay = Notification.Name("gfOpenDay")
}

/// Compact look at one day: ring, macros, weigh-in and every meal with its
/// foods, plus a jump into the diary for editing.
struct StatsDaySheet: View {
    let date: Date
    @Environment(\.dismiss) private var dismiss
    @Query private var settings: [UserSettings]
    @Query private var entries: [LogEntry]
    @Query private var weights: [WeightEntry]

    init(date: Date) {
        let start = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        self.date = start
        _entries = Query(filter: #Predicate<LogEntry> { $0.date >= start && $0.date < end },
                         sort: \LogEntry.createdAt)
        _weights = Query(filter: #Predicate<WeightEntry> { $0.date >= start && $0.date < end },
                         sort: \WeightEntry.date)
    }

    private var goal: Int { Int(settings.first?.dailyCalorieGoal ?? 0) }
    private func total(_ key: KeyPath<LogEntry, Double?>) -> Int {
        Int(entries.reduce(0) { $0 + ($1[keyPath: key] ?? 0) }.rounded())
    }
    private var kcal: Int { Int(entries.reduce(0) { $0 + $1.calories }.rounded()) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    CalorieRingHero(calories: kcal, goal: goal, size: 164)
                        .padding(.top, 4)

                    HStack(spacing: 8) {
                        MacroMiniRing(macro: .protein, grams: total(\.protein), goal: settings.first?.proteinGoal)
                        MacroMiniRing(macro: .carbs, grams: total(\.carbs), goal: settings.first?.carbsGoal)
                        MacroMiniRing(macro: .fat, grams: total(\.fat), goal: settings.first?.fatGoal)
                    }

                    if let weight = weights.last {
                        HStack(spacing: 10) {
                            Text("⚖️").font(.system(size: 20))
                            Text(String(format: "%.1f kg gewogen", weight.weight))
                                .font(.appBody.weight(.semibold))
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                        }
                        .padding(14)
                        .premiumCard()
                    }

                    if entries.isEmpty {
                        VStack(spacing: 6) {
                            Text("🍽️").font(.system(size: 34))
                            Text("An diesem Tag nichts geloggt")
                                .font(.appBody)
                                .foregroundStyle(Color.textSecondary)
                        }
                        .padding(.vertical, 20)
                    } else {
                        ForEach(MealType.allCases, id: \.self) { meal in
                            let mealEntries = entries.filter { $0.mealType == meal }
                            if !mealEntries.isEmpty {
                                mealCard(meal, mealEntries)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    let target = date
                    dismiss()
                    NotificationCenter.default.post(name: .gfOpenDay, object: target)
                } label: {
                    Label("Im Tagebuch öffnen", systemImage: "book.pages")
                        .font(.appHeadline)
                        .foregroundStyle(Color.bgPrimary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.seaGlass))
                        .shadow(color: Color.seaGlass.opacity(0.4), radius: 12, y: 5)
                }
                .buttonStyle(PremiumPressStyle())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.bgPrimary, ignoresSafeAreaEdges: .bottom)
                .accessibilityIdentifier("statsDay.openDiary")
            }
            .navigationTitle(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("statsDay.sheet")
    }

    private func mealCard(_ meal: MealType, _ items: [LogEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MealChipPicker.emoji(meal)).font(.system(size: 16))
                Text(meal.rawValue).font(.appHeadline).foregroundStyle(Color.textPrimary)
                Spacer()
                Text("\(Int(items.reduce(0) { $0 + $1.calories }.rounded()).formatted()) kcal")
                    .font(.appNumericSm)
                    .foregroundStyle(Color.textSecondary)
            }
            ForEach(items) { entry in
                HStack(spacing: 10) {
                    FoodThumbnail(foodName: entry.foodName, mealContext: meal, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.foodName)
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(1)
                        Text("\(PortionSource.formatQuantity(entry.servings)) \(entry.servingLabel ?? "Portion")")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                    }
                    Spacer()
                    Text("\(Int(entry.calories.rounded()))")
                        .font(.appNumericSm)
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
        .padding(14)
        .premiumCard()
    }
}
