import SwiftUI
import SwiftData
import WidgetKit

// MARK: - Date Navigation Row

struct DateNavigationRow: View {
    let date: Date
    let isToday: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onToday: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPrevious) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Color.bgSecondary)
                    .clipShape(Circle())
                    .minimumTapArea(visualSize: 36)
            }
            .buttonStyle(PremiumPressStyle())
            .accessibilityLabel("Vorheriger Tag")
            .accessibilityIdentifier("home.previousDay")

            Spacer()

            Button(action: onToday) {
                VStack(spacing: 1) {
                    Text(primaryDateLabel)
                        .font(.appTitle)
                        .foregroundStyle(Color.textPrimary)
                    Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .buttonStyle(PremiumPressStyle())
            .disabled(isToday)
            .accessibilityHint(isToday ? "" : "Zurück zu heute")

            Spacer()

            Button(action: onNext) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.textSecondary.opacity(isToday ? 0.25 : 1))
                    .frame(width: 36, height: 36)
                    .background(Color.bgSecondary.opacity(isToday ? 0.45 : 1))
                    .clipShape(Circle())
                    .minimumTapArea(visualSize: 36)
            }
            .buttonStyle(PremiumPressStyle())
            .disabled(isToday)
            .accessibilityLabel("Nächster Tag")
            .accessibilityIdentifier("home.nextDay")
        }
    }

    private static let compactDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "d. MMMM"
        return formatter
    }()

    private var primaryDateLabel: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Heute" }
        if calendar.isDateInYesterday(date) { return "Gestern" }
        if calendar.isDateInTomorrow(date) { return "Morgen" }
        return Self.compactDateFormatter.string(from: date)
    }
}

// MARK: - Empty Day Prompt

/// A slim one-line prompt: the meal slots below are the real call to action,
/// so an empty day no longer pushes them down behind a large illustration card.
struct EmptyDayPrompt: View {
    let onAdd: () -> Void

    var body: some View {
        Button(action: onAdd) {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.seaGlass)
                    .frame(width: 36, height: 36)
                    .background(Color.seaGlassDim, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Noch nichts geloggt")
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                    Text("Erste Mahlzeit eintragen")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.seaGlass, in: Circle())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(Color.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PremiumPressStyle())
        .accessibilityIdentifier("home.emptyDay.add")
    }
}

// MARK: - Incomplete Day

/// Quiet row under the meals: "not everything logged today". Marked days are
/// skipped by the adaptive algorithm (see `IncompleteDays`).
struct IncompleteDayToggle: View {
    let date: Date
    var onChanged: () -> Void = {}
    @State private var marked = false

    var body: some View {
        Button {
            marked.toggle()
            IncompleteDays.setMarked(marked, for: date)
            onChanged()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: marked ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(marked ? Color.seaGlass : Color.textTertiary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(marked ? "Als unvollständig markiert" : "Nicht alles geloggt?")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(marked ? Color.textPrimary : Color.textSecondary)
                    Text(marked
                         ? "Zählt nicht für deine Bedarfsschätzung"
                         : "Tag markieren, damit er die Schätzung nicht verfälscht")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.incompleteDay")
        .accessibilityValue(marked ? "markiert" : "nicht markiert")
        .task(id: IncompleteDays.key(for: date)) { marked = IncompleteDays.isMarked(date) }
    }
}

// MARK: - Undo Toast

struct UndoDeleteToast: View {
    let name: String
    let onUndo: () -> Void
    @State private var progress: Double = 1.0

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.appBody.weight(.semibold))
                .foregroundStyle(Color.textSecondary)

            Text("\"\(name)\" gelöscht")
                .font(.appBody)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)

            Spacer()

            Button(action: onUndo) {
                Text("Rückgängig")
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.themeBorder, lineWidth: 1)
            }
        )
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
        .onAppear {
            withAnimation(.linear(duration: 4.0)) {
                progress = 0
            }
        }
    }
}

// MARK: - Confidence Gate Card

/// Quiet "gathering data" state shown on Home when adaptive mode is active,
/// it's check-in day, but `AdaptiveAlgorithmService.confidenceGate` refused
/// the suggestion. Sage-olive tint (snack pair) — explicitly NOT a warning,
/// just an honest "we need more signal" message.
private struct ConfidenceGateCard: View {
    let missingWeighings: Int
    let missingLogDays: Int
    let missingCompleteDays: Int
    let reason: ReasonCode

    var body: some View {
        let tint = MealType.snack.pair.bg
        VStack(alignment: .leading, spacing: 8) {
            Text("WOCHEN-CHECK-IN")
                .font(.appPill).tracking(1.5)
                .foregroundStyle(Color.seaGlass)
            Text("Daten reichen diese Woche nicht")
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)
            Text(detailText)
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.16), tint.opacity(0.08)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
    }

    private var detailText: String {
        if reason == .insufficientHistory {
            return "Wir warten auf 14 volle Tage Trendverlauf, bevor sich dein Ziel ändert."
        }
        if reason == .highVariance {
            return "Die letzten Wiegungen schwanken zu stark. Diese Woche bleibt dein Ziel unverändert."
        }
        var parts: [String] = []
        if missingWeighings > 0 {
            parts.append("\(missingWeighings) Wiegung\(missingWeighings == 1 ? "" : "en") fehlt noch")
        }
        if missingLogDays > 0 {
            parts.append("\(missingLogDays) Log-Tag\(missingLogDays == 1 ? "" : "e") fehlen")
        } else if reason == .insufficientLogDays && missingCompleteDays > 0 {
            parts.append("\(missingCompleteDays) vollständig geloggte\(missingCompleteDays == 1 ? "r" : "") Tag\(missingCompleteDays == 1 ? "" : "e") fehl\(missingCompleteDays == 1 ? "t" : "en") noch")
        }
        return parts.isEmpty ? "Wir warten auf mehr Daten." : parts.joined(separator: " · ")
    }
}

// MARK: - Adaptive Mode Banner (Stage 10B-B2)

/// Promotes the Adaptive Mode feature on Home for users who haven't enabled it
/// yet and have at least 7 days of logging history. Dismissible — "Später" sets
/// a 14-day snooze so we don't nag.
private struct AdaptiveBannerCard: View {
    @Bindable var settings: UserSettings
    var onActivate: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            LetterTile(systemImage: "sparkles", tint: Color.seaGlass, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text("WUSSTEST DU?")
                    .font(.appPill).tracking(1.2)
                    .foregroundStyle(Color.seaGlass)
                Text("Aktiviere den Adaptiven Modus — wir passen dein Tagesziel wöchentlich an dein echtes Tempo an.")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Button(action: onActivate) {
                        HStack(spacing: 4) {
                            Text("Aktivieren")
                            Image(systemName: "arrow.right")
                        }
                        .font(.appCaption.weight(.bold))
                        .foregroundStyle(Color.seaGlass)
                    }
                    .buttonStyle(.plain)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            settings.adaptiveBannerDismissedAt = Date()
                        }
                    } label: {
                        Text("Später")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Color.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .premiumCard()
    }
}

// MARK: - First-Use Hint (Stage 10B-B3)

/// Single non-blocking caption pointing the new user at the meal slots. Shown once
/// then dismissed via `hasSeenFirstUseHint` AppStorage flag.
private struct FirstUseHint: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.point.down.fill")
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(Color.seaGlass)
            Text("Tippe auf eine Mahlzeit zum Loggen")
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - No Goal Banner

struct NoGoalBanner: View {
    let onTapSettings: () -> Void

    var body: some View {
        Button(action: onTapSettings) {
            HStack(spacing: 10) {
                Image(systemName: "target")
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
                Text("Kein Tagesziel gesetzt")
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("Einstellungen →")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color.seaGlassDim)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.seaGlass.opacity(0.2), lineWidth: 1)
            )
        }
    }
}

// MARK: - Home View

struct HomeView: View {
    /// Add and edit used to be two independent sheet states on the same view.
    /// On a historical-row tap SwiftUI could consume the transaction without
    /// presenting either sheet. One atomic route keeps payload + presentation
    /// together and makes every food-sheet transition deterministic.
    private enum FoodSheetRoute: Identifiable {
        case add(
            mealType: MealType,
            date: Date,
            initialFoodItemIDs: [UUID],
            macroGap: MacroGapContext? = nil
        )
        case edit(entryID: UUID)

        var id: String {
            switch self {
            case .add(let mealType, let date, let initialFoodItemIDs, let macroGap):
                let seed = initialFoodItemIDs.map(\.uuidString).joined(separator: ",")
                let focus = macroGap?.initialMacro.rawValue ?? "none"
                return "add:\(mealType.rawValue):\(date.timeIntervalSinceReferenceDate):\(seed):\(focus)"
            case .edit(let entryID):
                return "edit:\(entryID.uuidString)"
            }
        }
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var entries: [LogEntry]
    @Query private var settings: [UserSettings]
    @Query private var allWeighings: [WeightEntry]
    @Query private var allWaterEntries: [WaterEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var allCheckins: [WeeklyCheckin]
    // Backing data for the proactive one-tap combo card: recipes exclude
    // already-saved combos, foodItems resolve the combo's IDs at log time.
    @Query private var recipes: [Recipe]
    @Query private var allFoodItems: [FoodItem]
    @State private var viewModel = HomeViewModel()
    @State private var foodSheetRoute: FoodSheetRoute?
    @State private var pendingDeleteEntry: LogEntry? = nil
    /// The meal row currently swiped open (one at a time across all slots).
    @State private var openSwipeRowID: UUID? = nil
    @State private var deleteTask: Task<Void, Never>? = nil
    @State private var incompleteRevision = 0
    @State private var persistenceError: String?
    @State private var showSettings = false
    /// Freshly saved slot-as-meal Recipe — presented in the builder for naming.
    @State private var namingMealRecipe: Recipe? = nil
    @State private var showAdaptiveIntro = false
    /// Bumped when food lands on the shown day; drives the hero ring pop + haptic.
    @State private var logPulse = 0
    /// The centre "+" composer lives in ContentView, not in Home's own sheet route.
    @Environment(\.globalAddSheetPresented) private var globalAddSheetPresented
    @Environment(\.homeDateRequest) private var homeDateRequest
    @AppStorage("fastingCardVisible") private var fastingCardVisible = true

    init() {
        let waterCutoff = Calendar.current.date(
            byAdding: .day,
            value: -7,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _allWaterEntries = Query(filter: #Predicate<WaterEntry> { $0.date >= waterCutoff })
    }

    /// When the last real meal (≥ 50 kcal) was logged for today/yesterday, within the last day.
    private var lastMealAt: Date? {
        let now = Date()
        let cal = Calendar.current
        let cutoff = now.addingTimeInterval(-24 * 3600)
        let yesterdayStart = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now)) ?? cutoff
        return entries
            .filter { $0.date >= yesterdayStart && $0.calories >= FastingStore.breakingKcal && $0.createdAt >= cutoff }
            .map(\.createdAt)
            .max()
    }
    /// Any add-food composer covering Home (its own route or the global one).
    private var addSheetOpen: Bool { foodSheetRoute != nil || globalAddSheetPresented }
    /// Day entry count when the food sheet opened, to pulse once after it closes.
    @State private var countAtSheetOpen: Int?
    @State private var adaptiveIntroContinueRequested = false
    @AppStorage("hasSeenFirstUseHint") private var hasSeenFirstUseHint = false
    /// Shared snooze store with the Rezepte suggestions (RecipeSuggestionsList):
    /// dismissing the proactive Home card snoozes the same combo there too, and
    /// vice-versa. JSON `[fingerprint: Date]`.
    @AppStorage("dismissedRecipeCombos") private var dismissedCombosJSON: String = "{}"

    // Audit fix I-1: use the ensured-rooted helper so first-launch mutations
    // (banner dismissal, healthKitLastSync) persist instead of writing to an orphan.
    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }
    private var hasGoal: Bool { currentSettings.dailyCalorieGoal > 0 }

    /// Adaptive banner appears only when: adaptive mode is OFF, the user has ≥7
    /// days of log history, and the banner hasn't been dismissed in the last 14
    /// days. The history threshold avoids surfacing the feature too early — new
    /// users wouldn't have enough data for it to make sense.
    private var showAdaptiveBanner: Bool {
        guard !currentSettings.adaptiveModeEnabled else { return false }
        if let dismissed = currentSettings.adaptiveBannerDismissedAt {
            let twoWeeksAgo = Calendar.current.date(byAdding: .day, value: -14, to: Date()) ?? Date()
            if dismissed > twoWeeksAgo { return false }
        }
        guard let earliest = entries.map(\.date).min() else { return false }
        let days = Calendar.current.dateComponents([.day], from: earliest, to: Date()).day ?? 0
        return days >= 7
    }

    /// First-use hint shows only when the user has finished onboarding, has no
    /// entries at all yet, and hasn't already acknowledged the hint.
    private var showFirstUseHint: Bool {
        !hasSeenFirstUseHint
            && entries.isEmpty
            && currentSettings.hasSeenOnboarding
    }

    /// Show the check-in card on the most recent Sunday OR later if no checkin row
    /// exists yet for that Sunday. Hides once the user has acted on it.
    /// Uses `DateHelper.mostRecentSundayStart()` so the day-anchor is identical to what
    /// `WeeklyCheckinCardV2.record(...)` stores on disk — see audit fix C-1.
    private var shouldShowCheckinCard: Bool {
        guard currentSettings.adaptiveModeEnabled else { return false }
        let sundayDay = DateHelper.mostRecentSundayStart()
        // If adaptive mode was just set up or recalibrated since this Sunday, wait until next week.
        if let recalibrated = currentSettings.tdeeLastRecalibratedAt, recalibrated >= sundayDay {
            return false
        }
        return !allCheckins.contains { Calendar.current.isDate($0.date, inSameDayAs: sundayDay) }
    }

    private var targetReached: Bool {
        guard currentSettings.adaptiveModeEnabled,
              currentSettings.goalMode != .maintain,
              let target = currentSettings.targetWeightKg,
              let goalRate = currentSettings.weeklyRateKg,
              goalRate != 0,
              // Require an actual trend value — without ≥5 weighings TrendWeightCalculator
              // returns empty and we'd otherwise default to 0 and fire a false positive.
              let trend = TrendWeightCalculator.computeTrend(weighings: allWeighings).last?.trend
        else { return false }
        let latestMeasured = allWeighings.max(by: { $0.date < $1.date })?.weight
        return AdaptiveAlgorithmService.hasReachedTarget(
            current: trend,
            target: target,
            goalRateKgPerWeek: goalRate
        ) || latestMeasured.map {
            AdaptiveAlgorithmService.hasReachedTarget(
                current: $0,
                target: target,
                goalRateKgPerWeek: goalRate
            )
        } == true
    }

    private var dayEntries: [LogEntry] {
        entries.filter {
            DateHelper.isSameDay($0.date, viewModel.selectedDate)
            && $0.id != pendingDeleteEntry?.id
        }
    }

    private struct DayLogKey: Equatable {
        let day: Date
        let count: Int
    }

    /// Raw entry count for the shown day. Ignores the pending-delete filter so
    /// an undo (entry comes back) does not count as a new log.
    private var dayLogKey: DayLogKey {
        let day = Calendar.current.startOfDay(for: viewModel.selectedDate)
        return DayLogKey(day: day, count: entries.filter { DateHelper.isSameDay($0.date, day) }.count)
    }

    /// Share of the daily goal per slot; nil when no goal is set.
    private func mealTarget(for meal: MealType) -> Double? {
        let goal = currentSettings.dailyCalorieGoal
        guard goal > 0 else { return nil }
        let share: Double
        switch meal {
        case .breakfast: share = 0.25
        case .lunch:     share = 0.35
        case .dinner:    share = 0.30
        case .snack:     share = 0.10
        }
        return goal * share
    }

    /// Consecutive days with at least one entry, ending today. If today has
    /// nothing yet the streak still counts from yesterday, so it does not
    /// read as broken first thing in the morning.
    private var loggingStreak: Int {
        let calendar = Calendar.current
        let loggedDays = Set(entries.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: Date())
        if !loggedDays.contains(day) {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var count = 0
        while loggedDays.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    private func macroGapContext(startingWith macro: Macro) -> MacroGapContext {
        MacroGapContext(
            proteinRemaining: max(
                0,
                (currentSettings.proteinGoal ?? 0) - viewModel.totalProtein(from: dayEntries)
            ),
            carbsRemaining: max(
                0,
                (currentSettings.carbsGoal ?? 0) - viewModel.totalCarbs(from: dayEntries)
            ),
            fatRemaining: max(
                0,
                (currentSettings.fatGoal ?? 0) - viewModel.totalFat(from: dayEntries)
            ),
            calorieRemaining: max(
                0,
                currentSettings.dailyCalorieGoal - viewModel.totalCalories(from: dayEntries)
            ),
            initialMacro: macro
        )
    }

    private func handleDelete(_ entry: LogEntry) {
        // Commit any previously pending delete immediately
        if let prev = pendingDeleteEntry, prev.id != entry.id {
            commitDelete(prev)
        }
        deleteTask?.cancel()
        pendingDeleteEntry = entry
        viewModel.triggerImpactHaptic()
        deleteTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if let e = pendingDeleteEntry {
                    commitDelete(e)
                    pendingDeleteEntry = nil
                }
            }
        }
    }

    /// Removes the entry from SwiftData, updates the widget, and deletes HealthKit samples.
    private func commitDelete(_ entry: LogEntry) {
        if !FoodLogger.delete(
            [entry],
            context: modelContext,
            healthKit: healthKitService,
            settings: settings.first
        ) {
            persistenceError = "Der Eintrag konnte nicht gelöscht werden."
        }
    }

    private func flushPendingDelete() {
        deleteTask?.cancel()
        deleteTask = nil
        if let pending = pendingDeleteEntry {
            pendingDeleteEntry = nil
            commitDelete(pending)
        }
    }

    private func undoDelete() {
        deleteTask?.cancel()
        deleteTask = nil
        pendingDeleteEntry = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// "Nochmal loggen" — logs an identical entry on the same day + meal slot.
    private func handleDuplicate(_ entry: LogEntry) {
        guard FoodLogger.log(
            foodItem: entry.foodItem,
            foodName: entry.foodName,
            servings: entry.servings,
            servingLabel: entry.servingLabel,
            calories: entry.calories,
            protein: entry.protein,
            carbs: entry.carbs,
            fat: entry.fat,
            sugar: entry.sugar,
            fiber: entry.fiber,
            salt: entry.salt,
            mealType: entry.mealType,
            date: entry.date,
            context: modelContext,
            healthKit: healthKitService,
            settings: currentSettings
        ) != nil else {
            persistenceError = "Der Eintrag konnte nicht gespeichert werden."
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Bundles the slot's current entries into a Recipe (meal template) with
    /// exact quantities snapshotted from the LogEntries — works for quick-adds
    /// too, since RecipeIngredient tolerates a nil foodItem. Opens the builder
    /// right away so the user can name it.
    private func saveSlotAsMeal(_ mealType: MealType) {
        let slotEntries = dayEntries.filter { $0.mealType == mealType }
        guard !slotEntries.isEmpty else { return }
        let recipe = Recipe(name: mealType.rawValue)
        modelContext.insert(recipe)
        for e in slotEntries {
            let ingredient = RecipeIngredient(
                foodItem: e.foodItem,
                foodName: e.foodName,
                servings: e.servings,
                calories: e.calories,
                protein: e.protein,
                carbs: e.carbs,
                fat: e.fat,
                sugar: e.sugar,
                fiber: e.fiber,
                salt: e.salt
            )
            ingredient.recipe = recipe
            modelContext.insert(ingredient)
        }
        recipe.recomputeTotals()
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            persistenceError = error.localizedDescription
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        namingMealRecipe = recipe
    }

    /// "Verschieben zu…" — reassigns the meal slot. HealthKit tracks dietary
    /// energy/macros by date only (not meal), so no HK rewrite is needed.
    private func handleMove(_ entry: LogEntry, to meal: MealType) {
        guard entry.mealType != meal else { return }
        entry.mealType = meal
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            persistenceError = error.localizedDescription
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Widget snapshot

    private var todaysEntries: [LogEntry] {
        entries.filter { DateHelper.isSameDay($0.date, Date()) }
    }
    private var todayConsumed: Double {
        NutritionCalculator.totalCalories(from: todaysEntries)
    }
    private var todayWaterMl: Int {
        let day = Calendar.current.startOfDay(for: Date())
        return allWaterEntries
            .filter { Calendar.current.startOfDay(for: $0.date) == day }
            .reduce(0) { $0 + $1.amountMl }
    }
    /// Publishes today's totals to the shared App Group so the home-screen widget
    /// can render the ring without its own data store.
    private func updateWidgetSnapshot() {
        let today = todaysEntries
        WidgetSnapshotWriter.write(
            consumed: NutritionCalculator.totalCalories(from: today),
            goal: currentSettings.dailyCalorieGoal,
            protein: NutritionCalculator.totalProtein(from: today),
            carbs: NutritionCalculator.totalCarbs(from: today),
            fat: NutritionCalculator.totalFat(from: today),
            waterMl: todayWaterMl,
            waterGoalMl: currentSettings.dailyWaterGoalMl,
            proteinGoal: currentSettings.proteinGoal,
            carbsGoal: currentSettings.carbsGoal,
            fatGoal: currentSettings.fatGoal
        )
    }

    /// The most recent day before the selected day that has at least one entry —
    /// powers the "copy that day" prompt on an otherwise empty day.
    private var mostRecentPriorLoggedDay: Date? {
        let cal = Calendar.current
        let selDay = cal.startOfDay(for: viewModel.selectedDate)
        return Set(entries.map { cal.startOfDay(for: $0.date) })
            .filter { $0 < selDay }
            .max()
    }

    private func copyDayLabel(_ source: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(viewModel.selectedDate), cal.isDateInYesterday(source) {
            return "Von gestern übernehmen"
        }
        return "Vom \(DateHelper.shortFormatted(source)) übernehmen"
    }

    /// Yesterday's entries for `mealType`. Powers the per-slot "Von gestern
    /// übernehmen" chip — the whole-day banner only appears on fully planned
    /// days, while this fills a single skipped slot (e.g. the recurring
    /// breakfast) in one tap.
    private func yesterdaySlotEntries(for mealType: MealType) -> [LogEntry] {
        guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: viewModel.selectedDate) else { return [] }
        return entries.filter { DateHelper.isSameDay($0.date, yesterday) && $0.mealType == mealType }
    }

    /// "Gestern: Haferflocken +2 · 595 kcal" — nil hides the chip (slot filled
    /// today, nothing logged yesterday, or a combo suggestion already occupies
    /// the slot). Only offered for today, where "Gestern" reads correctly.
    private func yesterdaySlotHint(for mealType: MealType) -> String? {
        guard Calendar.current.isDateInToday(viewModel.selectedDate) else { return nil }
        // Today has exactly one contextual nudge. If the learned combo exists it
        // wins; otherwise only the current time-of-day slot may offer yesterday.
        guard activeSuggestion == nil else { return nil }
        guard mealType == MealType.suggestedForCurrentTime() else { return nil }
        // Includes a pending (undoable) delete — same rationale as copy-day:
        // copying while the original can still be restored would duplicate it.
        guard !filledSlotsOnSelectedDay().contains(mealType) else { return nil }
        let source = yesterdaySlotEntries(for: mealType)
        guard let first = source.first else { return nil }
        let kcal = NutritionCalculator.formatCalories(
            NutritionCalculator.totalCalories(from: source),
            useKJ: currentSettings.useKilojoules
        )
        let more = source.count > 1 ? " +\(source.count - 1)" : ""
        return "Gestern: \(first.foodName)\(more) · \(kcal)"
    }

    /// Copies yesterday's entries for `mealType` onto the selected day (micros
    /// included — same contract as copyDay/handleDuplicate).
    private func copySlotFromYesterday(_ mealType: MealType) {
        let source = yesterdaySlotEntries(for: mealType)
        guard !source.isEmpty else { return }
        copyEntries(source, mealType: mealType)
    }

    /// Meal slots that already hold at least one entry on the selected day. Unlike
    /// `dayEntries`, this INCLUDES a pending-delete entry: that entry is still on
    /// disk and may be restored via undo, so copy-day must treat its slot as filled
    /// — otherwise copying yesterday's slot in and then undoing the delete leaves
    /// two entries in the slot (double-counted totals).
    private func filledSlotsOnSelectedDay() -> Set<MealType> {
        Set(entries
            .filter { DateHelper.isSameDay($0.date, viewModel.selectedDate) }
            .map(\.mealType))
    }

    /// True when the source day has entries in at least one meal slot the selected day hasn't logged yet.
    private func copyDayWouldAdd(from sourceDay: Date) -> Bool {
        let cal = Calendar.current
        let src = cal.startOfDay(for: sourceDay)
        let filledSlots = filledSlotsOnSelectedDay()
        return entries.contains { cal.startOfDay(for: $0.date) == src && !filledSlots.contains($0.mealType) }
    }

    /// Copies entries from `sourceDay` into the selected day for meal slots not
    /// yet logged today — idempotent and safe on a partially-filled day.
    private func copyDay(from sourceDay: Date) {
        let cal = Calendar.current
        let src = cal.startOfDay(for: sourceDay)
        let filledSlots = filledSlotsOnSelectedDay()
        let toCopy = entries.filter { cal.startOfDay(for: $0.date) == src && !filledSlots.contains($0.mealType) }
        copyEntries(toCopy)
    }

    /// Today's meal slots that already hold an entry (pending deletes included,
    /// same reason as `filledSlotsOnSelectedDay`).
    private func filledSlotsToday() -> Set<MealType> {
        Set(entries.filter { Calendar.current.isDateInToday($0.date) }.map(\.mealType))
    }

    /// True when the selected past day would add at least one meal slot to today.
    private var repeatDayTodayAvailable: Bool {
        let cal = Calendar.current
        guard cal.startOfDay(for: viewModel.selectedDate) < cal.startOfDay(for: Date()),
              !dayEntries.isEmpty else { return false }
        let filled = filledSlotsToday()
        return dayEntries.contains { !filled.contains($0.mealType) }
    }

    /// "Heute nochmal essen": copies the viewed day into today's still-empty
    /// slots, then shows today so the result is visible.
    private func repeatSelectedDayToday() {
        let filled = filledSlotsToday()
        let toCopy = dayEntries.filter { !filled.contains($0.mealType) }
        copyEntries(toCopy, to: Date())
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { viewModel.goToToday() }
    }

    private func copyEntries(_ source: [LogEntry], mealType: MealType? = nil, to targetDate: Date? = nil) {
        guard !source.isEmpty else { return }
        let drafts = source.map { entry in
            FoodLogDraft(
                foodItem: entry.foodItem,
                foodName: entry.foodName,
                servings: entry.servings,
                servingLabel: entry.servingLabel,
                calories: entry.calories,
                protein: entry.protein,
                carbs: entry.carbs,
                fat: entry.fat,
                sugar: entry.sugar,
                fiber: entry.fiber,
                salt: entry.salt,
                mealType: mealType ?? entry.mealType,
                date: targetDate ?? viewModel.selectedDate
            )
        }
        guard FoodLogger.logBatch(
            drafts,
            context: modelContext,
            healthKit: healthKitService,
            settings: currentSettings
        ).count == drafts.count else {
            persistenceError = "Die Mahlzeit konnte nicht übernommen werden."
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private var repeatDayTodayButton: some View {
        Button(action: repeatSelectedDayToday) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.uturn.forward.circle.fill")
                    .font(.appBody.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heute nochmal essen")
                        .font(.appBody.weight(.semibold))
                    Text("Übernimmt diesen Tag in die noch leeren Mahlzeiten von heute")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
                Spacer()
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.seaGlass.opacity(0.12))
            .foregroundStyle(Color.seaGlass)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PremiumPressStyle())
        .accessibilityIdentifier("home.repeatDayToday")
    }

    @ViewBuilder
    private func copyDayPrompt(source: Date) -> some View {
        Button {
            copyDay(from: source)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.on.doc.fill")
                    .font(.appBody.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(copyDayLabel(source))
                        .font(.appBody.weight(.semibold))
                    Text("Übernimmt die noch leeren Mahlzeiten dieses Tages")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
                Spacer()
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.seaGlass.opacity(0.12))
            .foregroundStyle(Color.seaGlass)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Proactive one-tap meal combo

    /// Decoded snooze map (fingerprint → dismissal date), shared with the Rezepte tab.
    private var dismissedCombos: [String: Date] {
        guard let data = dismissedCombosJSON.data(using: .utf8) else { return [:] }
        return (try? JSONDecoder().decode([String: Date].self, from: data)) ?? [:]
    }

    /// The combo to surface inline today, plus the slot it belongs to. Runs ONLY
    /// for today — never on a past/future day. Builds visible combos exactly like
    /// RecipeSuggestionsList (detect → exclude saved recipes → exclude snoozed),
    /// then picks the current time-of-day slot's top combo if that slot is empty.
    private var activeSuggestion: (slot: MealType, combo: SuggestedCombo)? {
        guard Calendar.current.isDateInToday(viewModel.selectedDate) else { return nil }
        let detected = RecipeSuggestionService.detectCombos(from: entries)
        let withoutExisting = RecipeSuggestionService.excludingExistingRecipes(detected, recipes: recipes)
        let visible = RecipeSuggestionService.excludingDismissed(withoutExisting, dismissed: dismissedCombos)
        let filledSlots = Set(dayEntries.map(\.mealType))
        let slot = MealType.suggestedForCurrentTime()
        guard let combo = RecipeSuggestionService.suggestion(for: slot, from: visible, filledSlots: filledSlots) else {
            return nil
        }
        return (slot, combo)
    }

    /// German slot title for the card ("Dein Frühstück" …), mirroring
    /// RecipeSuggestionsList.titleFor.
    private func comboTitle(_ combo: SuggestedCombo) -> String {
        if let meal = combo.typicalMeal {
            return "Dein \(meal.rawValue)"
        }
        return "Wiederkehrende Kombo"
    }

    /// Resolves each combo FoodItem ID to its last-used (then default) portion and
    /// returns the chosen serving option + quantity. nil when the ID no longer
    /// resolves to a live FoodItem. Mirrors AddFoodSheet.quickLog.
    private func resolvedPortion(for id: UUID) -> (item: FoodItem, source: PortionSource, option: ServingOption, qty: Double)? {
        guard let item = allFoodItems.first(where: { $0.id == id }) else { return nil }
        let source = PortionSource(foodItem: item)
        let optionIndex: Int
        let qty: Double
        if let last = FoodLogger.mostRecentEntry(for: item, in: modelContext) {
            (optionIndex, qty) = source.selection(forLastServings: last.servings, label: last.servingLabel)
        } else {
            optionIndex = item.defaultServingIndex
            qty = source.option(at: item.defaultServingIndex).gramEquivalent == 1 ? 100 : 1
        }
        return (item, source, source.option(at: optionIndex), qty)
    }

    /// Total kcal shown on the card = sum of each resolved item's portion kcal.
    private func comboTotalCalories(_ combo: SuggestedCombo) -> Double {
        combo.foodItemIds.reduce(0) { acc, id in
            guard let r = resolvedPortion(for: id) else { return acc }
            return acc + r.source.totals(grams: r.option.gramEquivalent * r.qty).kcal
        }
    }

    /// Snoozes the combo for 30 days by writing its fingerprint → now into the
    /// shared AppStorage (same encode as RecipeSuggestionsList.dismiss).
    private func snoozeCombo(_ combo: SuggestedCombo) {
        var current = dismissedCombos
        current[combo.fingerprint] = Date()
        if let data = try? JSONEncoder().encode(current),
           let s = String(data: data, encoding: .utf8) {
            dismissedCombosJSON = s
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    // ── Adaptive banner (sits above hero so it doesn't push the
                    // primary content too far down — only present when gated by
                    // showAdaptiveBanner, so the no-banner layout is unchanged) ──
                    if showAdaptiveBanner {
                        AdaptiveBannerCard(settings: currentSettings) {
                            showAdaptiveIntro = true
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    // ── Hero section ──
                    // No gradient backdrop: the CalorieRingHero already carries
                    // a seaGlass shadow that provides visual weight, so an
                    // additional teal-tint background would double the brand
                    // statement and feel cluttered.
                    VStack(spacing: 12) {
                        DateNavigationRow(
                            date: viewModel.selectedDate,
                            isToday: viewModel.isToday(),
                            onPrevious: viewModel.previousDay,
                            onNext: viewModel.nextDay,
                            onToday: viewModel.goToToday
                        )

                        let currentDayEntries = dayEntries
                        PremiumDayHero(
                            calories: Int(viewModel.totalCalories(from: currentDayEntries).rounded()),
                            goal: Int(currentSettings.dailyCalorieGoal.rounded()),
                            proteinG: Int(viewModel.totalProtein(from: currentDayEntries).rounded()),
                            carbsG:   Int(viewModel.totalCarbs(from: currentDayEntries).rounded()),
                            fatG:     Int(viewModel.totalFat(from: currentDayEntries).rounded()),
                            proteinGoal: currentSettings.proteinGoal,
                            carbsGoal: currentSettings.carbsGoal,
                            fatGoal: currentSettings.fatGoal,
                            useKJ: currentSettings.useKilojoules,
                            streak: loggingStreak,
                            logPulse: logPulse,
                            onCloseMacroGap: { macro in
                                foodSheetRoute = .add(
                                    mealType: MealType.suggestedForCurrentTime(),
                                    date: viewModel.selectedDate,
                                    initialFoodItemIDs: [],
                                    macroGap: macroGapContext(startingWith: macro)
                                )
                            }
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 8)

                    // ── Content cards ──
                    VStack(spacing: 12) {
                        if fastingCardVisible && Calendar.current.isDateInToday(viewModel.selectedDate) {
                            FastingHomeCard(lastMealAt: lastMealAt)
                        }

                        if !hasGoal {
                            NoGoalBanner {
                                showSettings = true
                            }
                        }

                        if dayEntries.isEmpty {
                            EmptyDayPrompt {
                                // Audit fix P-1 + I-4: smart-default by time-of-day
                                // (00-10 = breakfast, 11-14 = lunch, 15-17 = snack, 18+ = dinner)
                                // instead of always hardcoding .breakfast. This wires up
                                // MealType.suggestedForCurrentTime which was otherwise dead.
                                foodSheetRoute = .add(
                                    mealType: MealType.suggestedForCurrentTime(),
                                    date: viewModel.selectedDate,
                                    initialFoodItemIDs: []
                                )
                            }
                        }
                        // Energy distribution still lives in Stats; Home now keeps
                        // calories and macro progress inside one sculpted summary.

                        // Adaptive cards stay above meals — they're actionable
                        // (check-in, target-reached celebration, forecast) and need to
                        // be visible without scrolling past the logging UI.
                        if targetReached {
                            TargetReachedCard(settings: currentSettings)
                        }

                        // Once the goal is reached, the completion transition is
                        // the only adaptive action that belongs here. Showing a
                        // check-in for the retired goal at the same time would ask
                        // the user to adjust a plan they have already completed.
                        if currentSettings.adaptiveModeEnabled && !targetReached {
                            if shouldShowCheckinCard {
                                let _ = incompleteRevision
                                let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
                                    weighings: allWeighings,
                                    logs: entries,
                                    currentTarget: currentSettings.dailyCalorieGoal,
                                    goalRateKgPerWeek: currentSettings.weeklyRateKg ?? 0,
                                    mode: currentSettings.goalMode ?? .maintain,
                                    // Smoothing prior: last check-in's TDEE, else the setup estimate.
                                    previousTDEE: allCheckins.first(where: { $0.tdeeEstimate != nil })?.tdeeEstimate
                                        ?? currentSettings.initialTDEE
                                )
                                if suggestion.suggestedTarget != nil {
                                    WeeklyCheckinCardV2(settings: currentSettings, suggestion: suggestion)
                                } else {
                                    // Confidence gate failed — quiet "gathering data" state.
                                    // Thresholds 4 weighings / 5 log days come from
                                    // AdaptiveAlgorithmService.confidenceGate.
                                    ConfidenceGateCard(
                                        missingWeighings: max(0, 4 - suggestion.dataSnapshot.weighingsCount7d),
                                        missingLogDays: max(0, 5 - suggestion.dataSnapshot.logDaysCount7d),
                                        missingCompleteDays: max(0, AdaptiveAlgorithmService.minimumCompleteDays14d
                                            - suggestion.dataSnapshot.completeLogDays14d),
                                        reason: suggestion.reasonCode
                                    )
                                }
                            }
                            // ForecastCardV2 moved to Stats > Gewicht so Home stays
                            // focused on the current day's logging surface. The
                            // forecast is analytical (projects weeks-out trajectories)
                            // and belongs with the rest of the weight analytics.
                        }

                        if showFirstUseHint {
                            FirstUseHint()
                                .transition(.opacity)
                        }

                        // Offer a one-tap copy of the most recent logged day whenever
                        // it would add at least one new meal slot — works on empty and
                        // partially-filled days alike; never duplicates existing slots.
                        if !Calendar.current.isDateInToday(viewModel.selectedDate),
                           let source = mostRecentPriorLoggedDay,
                           copyDayWouldAdd(from: source) {
                            copyDayPrompt(source: source)
                                .transition(.opacity)
                        }

                        if repeatDayTodayAvailable {
                            repeatDayTodayButton
                                .transition(.opacity)
                        }

                        let suggestion = activeSuggestion
                        ForEach(MealType.allCases, id: \.self) { mealType in
                            // Proactive one-tap combo: when this slot matches the
                            // detected suggestion and is empty today, render the card
                            // above the (now header-only) slot. The slot keeps its
                            // pill + "+" so the user can still add something else.
                            if let s = suggestion, s.slot == mealType {
                                ComboSuggestionCard(
                                    title: comboTitle(s.combo),
                                    combo: s.combo,
                                    totalCalories: comboTotalCalories(s.combo),
                                    useKJ: currentSettings.useKilojoules,
                                    onSelect: {
                                        foodSheetRoute = .add(
                                            mealType: s.combo.typicalMeal ?? s.slot,
                                            date: viewModel.selectedDate,
                                            initialFoodItemIDs: s.combo.foodItemIds
                                        )
                                    },
                                    onDismiss: {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            snoozeCombo(s.combo)
                                        }
                                    }
                                )
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            MealSlotView(
                                mealType: mealType,
                                entries: viewModel.entries(for: mealType, from: dayEntries),
                                useKJ: currentSettings.useKilojoules,
                                mealTarget: mealTarget(for: mealType),
                                onAdd: {
                                    foodSheetRoute = .add(
                                        mealType: mealType,
                                        date: viewModel.selectedDate,
                                        initialFoodItemIDs: []
                                    )
                                },
                                onDelete: { entry in
                                    handleDelete(entry)
                                },
                                onEdit: { entry in
                                    // Keep only the stable value id in @State. Holding a
                                    // SwiftData model object in sheet state was the source
                                    // of intermittent historical-row presentation drops.
                                    foodSheetRoute = .edit(entryID: entry.id)
                                },
                                onDuplicate: { entry in
                                    handleDuplicate(entry)
                                },
                                onMove: { entry, meal in
                                    handleMove(entry, to: meal)
                                },
                                onSaveAsMeal: {
                                    saveSlotAsMeal(mealType)
                                },
                                yesterdayHint: yesterdaySlotHint(for: mealType),
                                onCopyYesterday: { copySlotFromYesterday(mealType) },
                                openRowID: $openSwipeRowID,
                                onRowSwipe: {
                                    viewModel.lastRowSwipeAt = Date()
                                }
                            )
                        }

                        if !dayEntries.isEmpty,
                           viewModel.selectedDate <= Date() {
                            IncompleteDayToggle(date: viewModel.selectedDate) {
                                incompleteRevision += 1
                            }
                        }

                        // Body-metric cards live *below* the meal slots so the daily
                        // logging UI stays in the primary visual zone. The user
                        // explicitly asked for this order after TestFlight feedback
                        // — these cards were previously above the meals and pushed
                        // the logging UI off-screen on first load.
                        WeightTrackingCard(settings: currentSettings)

                        WorkoutSummaryCard(
                            date: viewModel.selectedDate,
                            healthSyncEnabled: currentSettings.healthKitSyncEnabled,
                            useKJ: currentSettings.useKilojoules
                        )

                        WaterCard(date: viewModel.selectedDate)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    // The scroll view ends at the tab bar; this clears the
                    // FAB that rises 14 pt above it, plus breathing room.
                    .padding(.bottom, 28)
                }
            }
            // Content scrolling under the clock read as a glitch; a solid strip
            // behind the status bar keeps it clean.
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear
                    .frame(height: 0)
                    .background(Color.bgPrimary.opacity(0.94), ignoresSafeAreaEdges: .top)
            }
            .navigationTitle("")
            .toolbar(.hidden, for: .navigationBar)
            // Day swiping must coexist with the meal-row buttons inside this
            // ScrollView. An exclusive parent gesture intermittently swallowed
            // taps when the finger moved a few points, which made historical
            // entries appear unresponsive.
            .simultaneousGesture(
                DragGesture(minimumDistance: 50)
                    .onEnded { value in
                        let h = value.translation.width
                        let v = value.translation.height
                        // Decidedly HORIZONTAL swipes only. The old check fired on
                        // translation.width alone, so any 50-pt vertical scroll with
                        // a few points of sideways drift silently switched the day.
                        guard abs(h) > 60, abs(h) > abs(v) * 1.5 else { return }
                        // The same drag swiped a meal row open — not a day change.
                        guard Date().timeIntervalSince(viewModel.lastRowSwipeAt) > 0.5 else { return }
                        if h < 0 && !viewModel.isToday() {
                            viewModel.nextDay()
                        } else if h > 0 {
                            viewModel.previousDay()
                        }
                    }
            )
            .overlay(alignment: .bottom) {
                if let entry = pendingDeleteEntry {
                    UndoDeleteToast(name: entry.foodName) {
                        undoDelete()
                    }
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: pendingDeleteEntry?.id)
            // Another day shows other rows; a stale open id would eat their first tap.
            .onChange(of: viewModel.selectedDate) { _, _ in openSwipeRowID = nil }
            .alert("Änderung konnte nicht gespeichert werden", isPresented: Binding(
                get: { persistenceError != nil },
                set: { if !$0 { persistenceError = nil } }
            )) {
                Button("OK", role: .cancel) { persistenceError = nil }
            } message: {
                Text(persistenceError ?? "Bitte versuche es erneut.")
            }
            .sheet(item: $foodSheetRoute) { route in
                switch route {
                case .add(let mealType, let date, let initialFoodItemIDs, let macroGap):
                    AddFoodSheet(
                        mealType: mealType,
                        date: date,
                        initialFoodItemIDs: initialFoodItemIDs,
                        macroGap: macroGap
                    )
                case .edit(let entryID):
                    if let entry = entries.first(where: { $0.id == entryID }) {
                        EditLogEntrySheet(entry: entry)
                    } else {
                        ContentUnavailableView(
                            "Eintrag nicht verfügbar",
                            systemImage: "exclamationmark.triangle"
                        )
                    }
                }
            }
            .sheet(item: $namingMealRecipe) { recipe in
                RecipeBuilderView(recipe: recipe)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            // Audit fix M-8: use onDismiss chaining instead of DispatchQueue.asyncAfter.
            // After the user taps "Weiter zum Setup", we open Settings so they land on
            // the Adaptive section where the actual activation flow lives.
            .sheet(isPresented: $showAdaptiveIntro, onDismiss: {
                if adaptiveIntroContinueRequested {
                    adaptiveIntroContinueRequested = false
                    showSettings = true
                }
            }) {
                AdaptiveModeIntroSheet(continueRequested: $adaptiveIntroContinueRequested)
            }
            // The log moment: a food added on the shown day pops the ring once.
            // While the add sheet is open (one-tap logging keeps it up) we wait
            // and pulse once it closes, so the user actually sees it.
            .onChange(of: dayLogKey) { old, new in
                guard old.day == new.day, new.count > old.count, !addSheetOpen else { return }
                logPulse += 1
            }
            .onChange(of: !addSheetOpen) { _, closed in
                if !closed {
                    countAtSheetOpen = dayLogKey.count
                } else if let start = countAtSheetOpen {
                    countAtSheetOpen = nil
                    guard dayLogKey.count > start else { return }
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        logPulse += 1
                    }
                }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: logPulse)
            // A day opened from Stats ("Im Tagebuch öffnen").
            .onChange(of: homeDateRequest.wrappedValue, initial: true) { _, requested in
                guard let requested else { return }
                viewModel.selectedDate = Calendar.current.startOfDay(for: requested)
                homeDateRequest.wrappedValue = nil
            }
            .onChange(of: entries.count) { _, newCount in
                // Once the user has actually logged something, retire the hint forever.
                if newCount > 0 && !hasSeenFirstUseHint {
                    hasSeenFirstUseHint = true
                }
            }
            // Keep the home-screen widget's snapshot fresh on any change to
            // today's totals, the goal, or when the view appears.
            .onChange(of: todayConsumed) { _, _ in updateWidgetSnapshot() }
            .onChange(of: currentSettings.dailyCalorieGoal) { _, _ in updateWidgetSnapshot() }
            .onChange(of: todayWaterMl) { _, _ in updateWidgetSnapshot() }
            .onAppear {
                viewModel.syncWithCurrentDay()
                updateWidgetSnapshot()
            }
            .onDisappear {
                flushPendingDelete()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { flushPendingDelete() }
                if phase == .active { viewModel.syncWithCurrentDay() }
            }
            // Fires at midnight while the app stays in the foreground.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                viewModel.syncWithCurrentDay()
            }
        }
    }
}

// MARK: - Widget data bridge
// `FuelWidgetSnapshot` and App Group keys live in `SharedContracts.swift` (shared by app + widget).

/// Writes the snapshot to the shared App Group and asks WidgetKit to refresh.
enum WidgetSnapshotWriter {
    static let appGroup = AppGroupConfig.identifier
    static let key = AppGroupConfig.fuelSnapshotKey

    @MainActor
    static func write(
        consumed: Double, goal: Double, protein: Double, carbs: Double, fat: Double,
        waterMl: Int, waterGoalMl: Int,
        proteinGoal: Double? = nil, carbsGoal: Double? = nil, fatGoal: Double? = nil
    ) {
        guard let defaults = UserDefaults(suiteName: appGroup) else { return }
        let snapshot = FuelWidgetSnapshot(
            dayStart: Calendar.current.startOfDay(for: Date()).timeIntervalSince1970,
            consumed: consumed,
            goal: goal,
            protein: protein,
            carbs: carbs,
            fat: fat,
            waterMl: waterMl,
            waterGoalMl: waterGoalMl,
            proteinGoal: proteinGoal,
            carbsGoal: carbsGoal,
            fatGoal: fatGoal
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if defaults.data(forKey: key) == data { return }
        defaults.set(data, forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Recomputes today's totals straight from the store and publishes them.
    /// Needed by log paths that can run while HomeView is unmounted — the global
    /// "+" FAB on another tab or the widget deep link — because HomeView's
    /// onChange observers only fire while Home is in the view hierarchy, leaving
    /// the widget stale until the next Home visit.
    @MainActor
    static func refreshToday(context: ModelContext, settings: UserSettings?) {
        guard let settings else { return }
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: Date())
        let nextDay = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        // Half-open range stays accurate across timezone shifts and restored backups.
        let todayLogs = (try? context.fetch(FetchDescriptor<LogEntry>(
            predicate: #Predicate { $0.date >= dayStart && $0.date < nextDay }
        ))) ?? []
        let todayWater = (try? context.fetch(FetchDescriptor<WaterEntry>(
            predicate: #Predicate { $0.date >= dayStart && $0.date < nextDay }
        ))) ?? []
        write(
            consumed: NutritionCalculator.totalCalories(from: todayLogs),
            goal: settings.dailyCalorieGoal,
            protein: NutritionCalculator.totalProtein(from: todayLogs),
            carbs: NutritionCalculator.totalCarbs(from: todayLogs),
            fat: NutritionCalculator.totalFat(from: todayLogs),
            waterMl: todayWater.reduce(0) { $0 + $1.amountMl },
            waterGoalMl: settings.dailyWaterGoalMl,
            proteinGoal: settings.proteinGoal,
            carbsGoal: settings.carbsGoal,
            fatGoal: settings.fatGoal
        )
    }
}


extension EnvironmentValues {
    /// True while ContentView's global add-food sheet (the tab bar "+") is up.
    @Entry var globalAddSheetPresented: Bool = false
}
