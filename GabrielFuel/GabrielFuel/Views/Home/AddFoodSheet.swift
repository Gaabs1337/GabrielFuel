import SwiftUI
import SwiftData

/// Three modes. Search is the landing view: with an empty query it shows the
/// history and suggestions, typing turns it into the ranked search. The barcode
/// scanner lives as a button inside the search field.
enum AddFoodTab: String, CaseIterable {
    case search = "Suchen"
    case quickAdd = "Schnell"
    case recipe = "Mahlzeiten"

    var icon: String {
        switch self {
        case .search:   return "magnifyingglass"
        case .quickAdd: return "bolt.fill"
        case .recipe:   return "fork.knife"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .search: return "Lebensmittel suchen"
        case .quickAdd: return "Kalorien schnell hinzufügen"
        case .recipe: return "Gespeicherte Mahlzeit hinzufügen"
        }
    }
}

enum FoodHistoryScope: String, CaseIterable {
    case meal = "Diese Mahlzeit"
    case all = "Alle"
    case favorites = "Favoriten"
}

struct AddFoodSheet: View {
    private struct CachedHistoryInsights {
        var previousMeal: MealLogSnapshot?
        var suggestedCombo: SuggestedCombo?
        var suggestions: [MealFoodSuggestion] = []
    }

    private struct UndoLogNotice: Identifiable {
        let id = UUID()
        let entries: [LogEntry]
        let drafts: [FoodLogDraft]
        let message: String
    }

    private struct MacroGapRecommendation: Identifiable {
        let item: FoodItem
        let draft: FoodLogDraft
        let macroAmount: Double
        let score: Double

        var id: UUID { item.id }
    }

    private enum PortionPickerRoute: Identifiable {
        case food(FoodItem)
        case catalog(GenericFood)
        case product(OFFProduct)

        var id: String {
            switch self {
            case .food(let item):       return "food:\(item.id.uuidString)"
            case .catalog(let food):    return "catalog:\(food.id)"
            case .product(let product): return "off:\(product.offId ?? product.barcode ?? product.displayName)"
            }
        }
    }

    let date: Date
    /// Optional smart-suggestion seed (Home combo card). The foods appear as a
    /// "Vorschlag" card; nothing is written until the user taps "Alle hinzufügen".
    let initialFoodItemIDs: [UUID]
    /// Optional goal lens opened from the Home macro summary. It changes only the
    /// recommendation order and suggested portion; nothing is auto-logged.
    let macroGap: MacroGapContext?
    /// Seeded from the init param (FAB = time-based, meal row = that slot) but
    /// changeable inside the sheet via the top segmented picker, so every log
    /// path can be redirected to any slot (e.g. Snacks) before logging.
    @State private var selectedMealType: MealType
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allFoodItems: [FoodItem]
    /// The add flow only needs a bounded history window. Keeping years of diary
    /// rows observed here made every sheet opening and suggestion refresh grow
    /// with the lifetime of the account.
    @Query private var allLogEntries: [LogEntry]
    @State private var viewModel = FoodDatabaseViewModel()
    @State private var activeTab: AddFoodTab
    @State private var showNewFoodItem = false
    @State private var newFoodInitialName = ""
    @State private var newFoodBarcode: String?
    /// A single route carries both the presentation flag and its payload. The old
    /// three-state setup could render an empty sheet for one frame because SwiftUI
    /// observed `showPortionPicker` before the selected item/product update.
    @State private var portionPickerRoute: PortionPickerRoute?
    @State private var pendingPortionRoute: PortionPickerRoute?
    @State private var showScanNotFound = false
    /// `ConfirmSheet` dismisses itself after invoking its action. Defer the
    /// manual-entry sheet until that dismissal completes, otherwise SwiftUI can
    /// drop the second presentation because both sheets briefly overlap.
    @State private var presentManualFoodAfterScanNotFound = false
    /// Non-"not found" lookup failures (rate-limit, OFF down, offline). Shown in a
    /// separate sheet so users aren't told a product "doesn't exist" when OFF is
    /// merely unreachable — that prompted needless manual duplicates.
    @State private var scanErrorMessage: String?
    @State private var lookupTask: Task<Void, Never>?
    /// The scanner is opened from the search field's barcode button and replaces
    /// the mode content until closed.
    @State private var isScanning = false
    /// Multi-scan flow: after logging a scanned product the sheet stays on the
    /// scanner (ready for the next package) and this toast confirms it.
    @State private var scanSuccess: ScanSuccess?

    struct ScanSuccess: Equatable {
        let name: String
        let kcal: Int
    }
    /// Stage 10A: search-row swipe actions surface the food-management flows
    /// that used to live in the deleted Lebensmittel tab.
    @State private var editingItem: FoodItem?
    @State private var deleteConfirmItem: FoodItem?
    @State private var commitError: String?
    /// Foods from the Home combo card, offered as one "Vorschlag" card.
    @State private var seededSuggestion: [FoodLogDraft] = []
    @State private var didSeedInitialSelection = false
    @State private var undoNotice: UndoLogNotice?
    @State private var undoTask: Task<Void, Never>?
    /// Staging keys of foods logged in the last moments. Their rows show a
    /// checkmark and ignore taps briefly, so a double tap can't log twice.
    @State private var recentlyLoggedKeys: Set<String> = []
    @State private var historyInsights = CachedHistoryInsights()
    @State private var selectedGapMacro: Macro?
    @State private var gapRecommendations: [MacroGapRecommendation] = []
    @State private var committedGapContributions: [Macro: Double] = [:]
    @EnvironmentObject private var networkMonitor: NetworkMonitor
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]

    init(
        mealType: MealType,
        date: Date,
        initialTab: AddFoodTab = .search,
        initialFoodItemIDs: [UUID] = [],
        macroGap: MacroGapContext? = nil
    ) {
        let historyCutoff = Calendar.current.date(byAdding: .day, value: -90, to: date) ?? .distantPast
        self.date = date
        self.initialFoodItemIDs = initialFoodItemIDs
        self.macroGap = macroGap
        self._selectedMealType = State(initialValue: mealType)
        self._activeTab = State(initialValue: initialTab)
        self._selectedGapMacro = State(initialValue: macroGap?.initialMacro)
        self._allLogEntries = Query(
            filter: #Predicate<LogEntry> { $0.date >= historyCutoff },
            sort: \LogEntry.createdAt,
            order: .reverse
        )
    }

    static func shortLabel(_ m: MealType) -> String {
        switch m {
        case .breakfast: return "Frühstück"
        case .lunch:     return "Mittag"
        case .dinner:    return "Abend"
        case .snack:     return "Snacks"
        }
    }

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    /// Builds the current serving for one food. Portion memory prefers the chosen
    /// meal slot, then falls back to the globally latest serving, then the default.
    private func draft(for item: FoodItem) -> FoodLogDraft {
        let source = PortionSource(foodItem: item)
        let optionIndex: Int
        let qty: Double
        if let last = FoodLogger.mostRecentEntry(for: item, mealType: selectedMealType, in: modelContext) {
            (optionIndex, qty) = source.selection(forLastServings: last.servings, label: last.servingLabel)
        } else {
            optionIndex = item.defaultServingIndex
            qty = source.option(at: item.defaultServingIndex).gramEquivalent == 1 ? 100 : 1
        }
        let opt = source.option(at: optionIndex)
        let t = source.totals(grams: opt.gramEquivalent * qty)
        let m = source.micros(grams: opt.gramEquivalent * qty)
        return FoodLogDraft(
            foodItem: item,
            foodName: item.name,
            servings: qty,
            servingLabel: opt.name,
            calories: t.kcal,
            protein: t.protein,
            carbs: t.carbs,
            fat: t.fat,
            sugar: m.sugar,
            fiber: m.fiber,
            salt: m.salt,
            mealType: selectedMealType,
            date: date
        )
    }

    private func macroValue(_ macro: Macro, in draft: FoodLogDraft) -> Double {
        switch macro {
        case .protein: return draft.protein ?? 0
        case .carbs: return draft.carbs ?? 0
        case .fat: return draft.fat ?? 0
        }
    }

    private var selectedGapRemaining: Double {
        guard let macroGap, let selectedGapMacro else { return 0 }
        let committed = committedGapContributions[selectedGapMacro, default: 0]
        return max(0, macroGap.remaining(for: selectedGapMacro) - committed)
    }

    /// Builds a realistic serving aimed at the selected gap. Scaling is capped to
    /// 0.5–2.5× the user's meal-specific serving, then rounded to 5 g/ml or a
    /// quarter named portion. This avoids technically exact but absurd suggestions.
    private func gapRecommendation(
        for item: FoodItem,
        macro: Macro,
        gap: Double,
        calorieBudget: Double
    ) -> MacroGapRecommendation? {
        let source = PortionSource(foodItem: item)
        let remembered = allLogEntries.first {
            $0.foodItem?.id == item.id && $0.mealType == selectedMealType
        } ?? allLogEntries.first { $0.foodItem?.id == item.id }

        let optionIndex: Int
        let baselineQuantity: Double
        if let remembered {
            (optionIndex, baselineQuantity) = source.selection(
                forLastServings: remembered.servings,
                label: remembered.servingLabel
            )
        } else {
            optionIndex = item.defaultServingIndex
            baselineQuantity = source.option(at: item.defaultServingIndex).gramEquivalent == 1 ? 100 : 1
        }

        let option = source.option(at: optionIndex)
        let perQuantity = source.totals(grams: option.gramEquivalent)
        let macroPerQuantity: Double
        switch macro {
        case .protein: macroPerQuantity = perQuantity.protein ?? 0
        case .carbs: macroPerQuantity = perQuantity.carbs ?? 0
        case .fat: macroPerQuantity = perQuantity.fat ?? 0
        }
        guard macroPerQuantity > 0.05 else { return nil }

        let idealQuantity = gap / macroPerQuantity
        let lowerBound = max(0.25, baselineQuantity * 0.5)
        let upperBound = max(lowerBound, baselineQuantity * 2.5)
        var quantity = min(max(idealQuantity, lowerBound), upperBound)
        if option.gramEquivalent == 1 {
            quantity = max(5, (quantity / 5).rounded() * 5)
        } else {
            quantity = max(0.25, (quantity * 4).rounded() / 4)
        }
        quantity = min(max(quantity, lowerBound), upperBound)

        let grams = option.gramEquivalent * quantity
        let totals = source.totals(grams: grams)
        let micros = source.micros(grams: grams)
        let draft = FoodLogDraft(
            foodItem: item,
            foodName: item.name,
            servings: quantity,
            servingLabel: option.name,
            calories: totals.kcal,
            protein: totals.protein,
            carbs: totals.carbs,
            fat: totals.fat,
            sugar: micros.sugar,
            fiber: micros.fiber,
            salt: micros.salt,
            mealType: selectedMealType,
            date: date
        )
        let supplied = macroValue(macro, in: draft)
        guard supplied >= 1 else { return nil }

        let closeness = 1 - min(abs(supplied - gap) / max(gap, 1), 1)
        let energyPerGram = macro == .fat ? 9.0 : 4.0
        let macroShare = min(1, supplied * energyPerGram / max(totals.kcal, 1))
        let mealAffinity = remembered?.mealType == selectedMealType ? 0.08 : 0
        let favoriteBoost = item.isFavorite ? 0.08 : 0
        let caloriePenalty = calorieBudget > 0 && totals.kcal > calorieBudget * 1.1 ? 0.22 : 0
        let overshootPenalty = supplied > gap * 1.2 ? 0.12 : 0
        let score = closeness * 0.58 + macroShare * 0.26
            + mealAffinity + favoriteBoost - caloriePenalty - overshootPenalty
        return MacroGapRecommendation(item: item, draft: draft, macroAmount: supplied, score: score)
    }

    private func refreshMacroGapRecommendations() {
        guard let macroGap, let selectedGapMacro else {
            gapRecommendations = []
            return
        }
        let gap = macroGap.remaining(for: selectedGapMacro)
        gapRecommendations = allFoodItems.compactMap {
            gapRecommendation(
                for: $0,
                macro: selectedGapMacro,
                gap: gap,
                calorieBudget: macroGap.calorieRemaining
            )
        }
        .sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending
        }
        .prefix(6)
        .map { $0 }
    }

    /// Every add action logs immediately; the undo toast is the safety net.
    /// Health mirroring waits until the undo window has passed, so an undone log
    /// never reaches Apple Health.
    private func logNow(_ drafts: [FoodLogDraft], message: String) {
        guard !drafts.isEmpty else { return }
        let entries = FoodLogger.logBatch(
            drafts,
            context: modelContext,
            healthKit: healthKitService,
            settings: currentSettings,
            healthKitDelay: .seconds(4.25)
        )
        guard !entries.isEmpty else {
            commitError = "Das Lebensmittel konnte nicht gespeichert werden. Bitte versuche es erneut."
            return
        }
        adjustGapContributions(by: drafts, sign: 1)
        markRecentlyLogged(drafts)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        presentUndo(for: entries, drafts: drafts, message: message)
    }

    private func adjustGapContributions(by drafts: [FoodLogDraft], sign: Double) {
        for macro in Macro.allCases {
            committedGapContributions[macro, default: 0] += sign * drafts.reduce(0) {
                $0 + macroValue(macro, in: $1)
            }
        }
    }

    private func markRecentlyLogged(_ drafts: [FoodLogDraft]) {
        let keys = Set(drafts.map(\.stagingKey))
        recentlyLoggedKeys.formUnion(keys)
        Task {
            try? await Task.sleep(for: .seconds(4))
            await MainActor.run { recentlyLoggedKeys.subtract(keys) }
        }
    }

    private func wasJustLogged(_ draft: FoodLogDraft) -> Bool {
        recentlyLoggedKeys.contains(draft.stagingKey)
    }

    private func quickLog(_ item: FoodItem) {
        let draft = draft(for: item)
        guard !wasJustLogged(draft) else { return }
        logNow([draft], message: "\(item.name) hinzugefügt")
    }

    /// "+" on a catalog search result logs the food's default serving.
    private func quickLogCatalog(_ food: GenericFood) {
        let preview = viewModel.makeFoodItem(from: food)
        let source = PortionSource(foodItem: preview)
        let option = source.option(at: source.defaultServingIndex)
        let grams = option.gramEquivalent * source.defaultQuantity
        let totals = source.totals(grams: grams)
        let micros = source.micros(grams: grams)
        let draft = FoodLogDraft(
            catalogFood: food,
            foodName: preview.name,
            servings: source.defaultQuantity,
            servingLabel: option.name,
            calories: totals.kcal,
            protein: totals.protein,
            carbs: totals.carbs,
            fat: totals.fat,
            sugar: micros.sugar,
            fiber: micros.fiber,
            salt: micros.salt,
            mealType: selectedMealType,
            date: date
        )
        guard !wasJustLogged(draft) else { return }
        logNow([draft], message: "\(preview.name) hinzugefügt")
    }

    private func repeatLog(_ entry: LogEntry) {
        let draft = FoodLogDraft(repeating: entry, mealType: selectedMealType, date: date)
        guard !wasJustLogged(draft) else { return }
        logNow([draft], message: "\(entry.foodName) hinzugefügt")
    }

    private func presentUndo(for entries: [LogEntry], drafts: [FoodLogDraft], message: String) {
        undoTask?.cancel()
        let notice = UndoLogNotice(entries: entries, drafts: drafts, message: message)
        undoNotice = notice
        undoTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if undoNotice?.id == notice.id { undoNotice = nil }
            }
        }
    }

    private func undoLastLog() {
        guard let notice = undoNotice else { return }
        undoTask?.cancel()
        guard FoodLogger.delete(
            notice.entries,
            context: modelContext,
            healthKit: healthKitService,
            settings: currentSettings
        ) else {
            commitError = "Das Rückgängigmachen konnte nicht gespeichert werden. Bitte versuche es erneut."
            return
        }
        adjustGapContributions(by: notice.drafts, sign: -1)
        recentlyLoggedKeys.subtract(notice.drafts.map(\.stagingKey))
        undoNotice = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Seeds the search reranker's recency boost from the last 30 days of logs.
    private func refreshRecentScores() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? .distantPast
        let scores = FoodDatabaseViewModel.recentLogScores(
            allLogEntries.filter { $0.createdAt >= cutoff },
            now: Date()
        )
        viewModel.recentItemIds = Set(scores.filter { $0.value > 0 }.keys)
    }

    /// Rebuild the relatively expensive groupings only when the observed history
    /// changes or the user switches meal slots, not on every SwiftUI body update.
    private func refreshHistoryInsights() {
        let mealAlreadyFilled = allLogEntries.contains {
            DateHelper.isSameDay($0.date, date) && $0.mealType == selectedMealType
        }
        let previousMeal = mealAlreadyFilled ? nil : FoodDatabaseViewModel.mostRecentMeal(
            before: date,
            mealType: selectedMealType,
            from: allLogEntries
        )
        let suggestedCombo = RecipeSuggestionService.detectCombos(from: allLogEntries, windowDays: 42)
            .filter { $0.typicalMeal == selectedMealType }
            .max { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count < rhs.count }
                return lhs.lastSeen < rhs.lastSeen
            }
        let suggestions = FoodDatabaseViewModel.foodSuggestions(
            for: selectedMealType,
            on: date,
            from: allLogEntries,
            limit: 3
        )
        historyInsights = CachedHistoryInsights(
            previousMeal: previousMeal,
            suggestedCombo: suggestedCombo,
            suggestions: suggestions
        )
    }

    private func repeatPreviousMeal(_ snapshot: MealLogSnapshot) {
        let drafts = snapshot.entries.map {
            FoodLogDraft(repeating: $0, mealType: selectedMealType, date: date)
        }
        logNow(drafts, message: "\(Self.shortLabel(selectedMealType)) übernommen")
    }

    private func logSuggestedCombo(_ combo: SuggestedCombo) {
        let drafts = combo.foodItemIds.compactMap { id -> FoodLogDraft? in
            guard let item = allFoodItems.first(where: { $0.id == id }) else { return nil }
            return draft(for: item)
        }
        guard !drafts.isEmpty else { return }
        logNow(drafts, message: "Kombi hinzugefügt")
    }

    /// Resolves a scanned barcode against OFF. Distinguishes "doesn't exist"
    /// (offer manual entry) from transient failures (rate-limit, server down,
    /// offline) and keeps the lookup cancellable from the scanner overlay.
    private func handleBarcodeScan(_ barcode: String) {
        if let local = viewModel.localItem(barcode: barcode, context: modelContext) {
            portionPickerRoute = .food(local)
            return
        }
        if let catalogFood = GenericFoodCatalog.shared.lookup(barcode: barcode) {
            portionPickerRoute = .catalog(catalogFood)
            return
        }
        guard networkMonitor.isConnected else {
            scanErrorMessage = "Du bist offline. Barcode-Suche braucht eine Internetverbindung."
            return
        }
        lookupTask?.cancel()
        lookupTask = Task {
            do {
                let product = try await viewModel.lookupBarcode(barcode)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    // A slow lookup can resolve after the user moved to another
                    // method tab (and maybe opened a different portion picker
                    // there) — presenting the OFF picker then would hijack that
                    // flow and log the scanned product instead of the chosen food.
                    guard isScanning else { return }
                    portionPickerRoute = .product(product)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    // Same guard as the success path: don't park "not found" /
                    // error sheet state while the barcode branch is unmounted —
                    // it would resurface as a stale sheet on the next tab visit.
                    guard isScanning else { return }
                    switch error {
                    case OFFError.notFound, OFFError.incompleteData:
                        newFoodBarcode = barcode
                        showScanNotFound = true
                    case OFFError.rateLimited:
                        scanErrorMessage = "Zu viele Anfragen an OpenFoodFacts. Warte einen Moment und scanne erneut."
                    default:
                        scanErrorMessage = "OpenFoodFacts ist gerade nicht erreichbar. Versuch es später noch einmal."
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var macroGapGuide: some View {
        if let macroGap, let selectedGapMacro {
            let originalGap = macroGap.remaining(for: selectedGapMacro)
            let completed = max(0, originalGap - selectedGapRemaining)

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MAKRO-ZIELHILFE")
                            .font(.appPill)
                            .tracking(1.05)
                            .foregroundStyle(selectedGapMacro.pair.fg)
                        Text(
                            selectedGapRemaining < 1
                                ? "\(selectedGapMacro.shortLabel)-Lücke geschlossen"
                                : "Noch \(Int(selectedGapRemaining.rounded())) g \(selectedGapMacro.shortLabel)"
                        )
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText())
                    }

                    Spacer()

                    HStack(spacing: 3) {
                        ForEach(macroGap.availableMacros, id: \.self) { macro in
                            Button {
                                withAnimation(AppMotion.quick) { self.selectedGapMacro = macro }
                            } label: {
                                Text(macro == .carbs ? "C" : String(macro.shortLabel.prefix(1)))
                                    .font(.appPill)
                                    .frame(width: 29, height: 27)
                                    .foregroundStyle(
                                        selectedGapMacro == macro ? Color.bgPrimary : macro.pair.fg
                                    )
                                    .background(
                                        selectedGapMacro == macro ? macro.pair.bg : macro.pair.bg.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                            }
                            .buttonStyle(PremiumPressStyle())
                            .accessibilityLabel("\(macro.label)-Lücke anzeigen")
                            .accessibilityAddTraits(selectedGapMacro == macro ? .isSelected : [])
                        }
                    }
                }

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(selectedGapMacro.pair.bg.opacity(0.13))
                        Capsule()
                            .fill(selectedGapMacro.pair.bg)
                            .frame(
                                width: geometry.size.width
                                    * min(completed / max(originalGap, 1), 1)
                            )
                    }
                }
                .frame(height: 4)

                if selectedGapRemaining < 1 {
                    Label("Lücke passend geschlossen", systemImage: "checkmark.circle.fill")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.seaGlass)
                        .transition(.opacity)
                } else if gapRecommendations.isEmpty {
                    Text("Für dieses Makro fehlen noch Lebensmittel mit vollständigen Nährwerten.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                } else if activeTab == .search {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text("Passende Portionen aus deiner Sammlung")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: AppSpacing.xs) {
                                ForEach(gapRecommendations) { recommendation in
                                    let queued = wasJustLogged(recommendation.draft)
                                    Button {
                                        guard !queued else { return }
                                        logNow(
                                            [recommendation.draft],
                                            message: "\(recommendation.item.name) hinzugefügt"
                                        )
                                    } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack {
                                                Text("\(Int(recommendation.macroAmount.rounded())) g")
                                                    .font(.appNumericSm)
                                                    .foregroundStyle(selectedGapMacro.pair.fg)
                                                Spacer()
                                                Image(systemName: queued ? "checkmark.circle.fill" : "plus.circle.fill")
                                                    .font(.system(size: 17, weight: .semibold))
                                                    .foregroundStyle(Color.seaGlass)
                                            }
                                            Text(recommendation.item.name)
                                                .font(.appCaption.weight(.semibold))
                                                .foregroundStyle(Color.textPrimary)
                                                .lineLimit(2)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            Text(
                                                "\(PortionSource.formatQuantity(recommendation.draft.servings)) "
                                                    + "\(recommendation.draft.servingLabel ?? "Portion") · "
                                                    + "\(Int(recommendation.draft.calories.rounded())) kcal"
                                            )
                                            .font(.appPill)
                                            .foregroundStyle(Color.textTertiary)
                                            .lineLimit(1)
                                        }
                                        .padding(10)
                                        .frame(width: 174, height: 96, alignment: .topLeading)
                                        .background(
                                            selectedGapMacro.pair.bg.opacity(queued ? 0.14 : 0.065),
                                            in: RoundedRectangle(
                                                cornerRadius: AppRadius.control,
                                                style: .continuous
                                            )
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous)
                                                .strokeBorder(
                                                    selectedGapMacro.pair.bg.opacity(queued ? 0.34 : 0.12),
                                                    lineWidth: 0.75
                                                )
                                        )
                                    }
                                    .buttonStyle(PremiumPressStyle())
                                    .accessibilityLabel(
                                        "\(recommendation.item.name), "
                                            + "\(Int(recommendation.macroAmount.rounded())) Gramm "
                                            + "\(selectedGapMacro.label)"
                                    )
                                }
                            }
                        }
                    }
                } else {
                    Text("Wechsle zu Suchen für passende Vorschläge.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .padding(AppSpacing.sm)
            .background(
                LinearGradient(
                    colors: [Color.bgSecondary, selectedGapMacro.pair.bg.opacity(0.045)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
            )
            .padding(.horizontal, AppSpacing.md)
            .padding(.bottom, AppSpacing.xs)
            .animation(AppMotion.quick, value: selectedGapRemaining)
            .accessibilityIdentifier("addfood.macroGapGuide")
        }
    }

    /// One card for the foods suggested by the Home combo card.
    @ViewBuilder
    private var seededSuggestionCard: some View {
        if !seededSuggestion.isEmpty {
            let kcal = Int(seededSuggestion.reduce(0) { $0 + $1.calories }.rounded())
            HistoryInsightRow(
                icon: "sparkles",
                title: seededSuggestion.map(\.foodName).joined(separator: " + "),
                subtitle: "Vorschlag · \(kcal) kcal",
                actionLabel: "Alle hinzufügen"
            ) {
                let drafts = seededSuggestion
                seededSuggestion = []
                logNow(drafts, message: "Kombi hinzugefügt")
            }
            .padding(12)
            .background(Color.bgSecondary, in: RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
            .padding(.horizontal, AppSpacing.md)
            .padding(.bottom, AppSpacing.xs)
            .accessibilityIdentifier("addfood.seededSuggestion")
        }
    }

    /// Landing view: search field on top (barcode inside). Empty query shows the
    /// history and suggestions, typing shows the ranked search results.
    private var searchContent: some View {
        VStack(spacing: 0) {
            SearchField(
                text: $viewModel.searchText,
                placeholder: "Lebensmittel suchen…",
                fieldIdentifier: "addfood.search",
                onScan: { isScanning = true }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if viewModel.searchText.isEmpty {
                FoodHistoryView(
                    mealType: selectedMealType,
                    date: date,
                    logEntries: allLogEntries,
                    allFoodItems: allFoodItems,
                    previousMeal: historyInsights.previousMeal,
                    suggestedCombo: historyInsights.suggestedCombo,
                    suggestions: historyInsights.suggestions,
                    justLoggedKeys: recentlyLoggedKeys,
                    onSelectFoodItem: { portionPickerRoute = .food($0) },
                    onRepeatLog: repeatLog,
                    onQuickLog: quickLog,
                    onRepeatMeal: repeatPreviousMeal,
                    onLogCombo: logSuggestedCombo,
                    onEditItem: { editingItem = $0 },
                    onDeleteItem: { deleteConfirmItem = $0 }
                )
            } else {
                SearchFoodView(
                    viewModel: viewModel,
                    isConnected: networkMonitor.isConnected,
                    onSelectResult: { result in
                        switch result {
                        case .generic(let food):
                            portionPickerRoute = .catalog(food)
                        case .local(let item):
                            portionPickerRoute = .food(item)
                        case .off(let product):
                            portionPickerRoute = .product(product)
                        }
                    },
                    onCreateNew: {
                        newFoodInitialName = viewModel.searchText
                        newFoodBarcode = nil
                        showNewFoodItem = true
                    },
                    onQuickLog: { item in quickLog(item) },
                    onQuickLogCatalog: { food in quickLogCatalog(food) },
                    justLoggedKeys: recentlyLoggedKeys,
                    mealType: selectedMealType,
                    onEditItem: { item in editingItem = item },
                    onDeleteItem: { item in deleteConfirmItem = item }
                )
            }
        }
    }

    private var scannerContent: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Barcode scannen", systemImage: "barcode.viewfinder")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Button("Fertig") { isScanning = false }
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("addfood.closeScanner")
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.bottom, AppSpacing.xs)

            BarcodeScannerView(
                onScan: { barcode in handleBarcodeScan(barcode) },
                isActive: Binding(
                    get: { isScanning && portionPickerRoute == nil && !showScanNotFound && !showNewFoodItem && scanErrorMessage == nil },
                    set: { _ in }
                ),
                onCancelLookup: {
                    lookupTask?.cancel()
                    lookupTask = nil
                }
            )
            .sheet(isPresented: $showScanNotFound, onDismiss: {
                guard presentManualFoodAfterScanNotFound else { return }
                presentManualFoodAfterScanNotFound = false
                showNewFoodItem = true
            }) {
                ConfirmSheet(
                    title: "Produkt nicht gefunden",
                    message: "Dieser Barcode ist nicht in der Datenbank. Möchtest du das Lebensmittel manuell anlegen?",
                    actions: [
                        .init(label: "Manuell anlegen", role: .primary) {
                            newFoodInitialName = ""
                            presentManualFoodAfterScanNotFound = true
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
            .sheet(isPresented: Binding(
                get: { scanErrorMessage != nil },
                set: { if !$0 { scanErrorMessage = nil } }
            )) {
                ConfirmSheet(
                    title: "Suche fehlgeschlagen",
                    message: scanErrorMessage ?? "",
                    actions: [.init(label: "OK", role: .neutral) {}]
                )
            }
            .overlay(alignment: .top) {
                if let success = scanSuccess {
                    ScanSuccessToast(name: success.name, kcal: success.kcal)
                        .padding(.top, 24)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: scanSuccess)
        }
    }

    /// Prefers the selected meal's last quantity for a food before the default.
    private func rememberedSelection(for item: FoodItem) -> (optionIndex: Int, quantity: Double)? {
        FoodLogger.mostRecentEntry(for: item, mealType: selectedMealType, in: modelContext).map {
            PortionSource(foodItem: item).selection(forLastServings: $0.servings, label: $0.servingLabel)
        }
    }

    private func logFromPicker(_ draft: FoodLogDraft) {
        logNow([draft], message: "\(draft.foodName) hinzugefügt")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Mahlzeit", selection: $selectedMealType) {
                    ForEach(MealType.allCases, id: \.self) { m in
                        Text(Self.shortLabel(m)).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("addfood.mealPicker")
                .padding(.horizontal)
                .padding(.top, 6)

                AddFoodModeBar(selection: $activeTab)
                .accessibilityIdentifier("addfood.methodPicker")
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                macroGapGuide

                if isScanning {
                    scannerContent
                } else {
                    switch activeTab {
                    case .search:
                        seededSuggestionCard
                        searchContent
                    case .quickAdd:
                        QuickAddView(
                            mealType: selectedMealType,
                            date: date,
                            onPrepare: { logFromPicker($0) }
                        ) {
                            activeTab = .search
                        }
                    case .recipe:
                        RecipeListView(
                            logContext: (selectedMealType, date),
                            onLogged: { activeTab = .search },
                            onPrepare: { logFromPicker($0) }
                        )
                    }
                }
            }
            .navigationTitle("Lebensmittel hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            // Switching modes closes the scanner; leaving the scanner abandons any
            // in-flight lookup — its continuation must never fire into another
            // mode's UI state.
            .onChange(of: activeTab) { _, _ in isScanning = false }
            .onChange(of: isScanning) { _, scanning in
                if !scanning {
                    lookupTask?.cancel()
                    lookupTask = nil
                }
            }
            .onChange(of: viewModel.searchText) {
                viewModel.triggerOFFSearch(isConnected: networkMonitor.isConnected, localItems: allFoodItems)
            }
            .task {
                refreshHistoryInsights()
                refreshMacroGapRecommendations()
                refreshRecentScores()
                guard !didSeedInitialSelection, !initialFoodItemIDs.isEmpty else { return }
                didSeedInitialSelection = true
                let ids = Set(initialFoodItemIDs)
                seededSuggestion = allFoodItems.filter { ids.contains($0.id) }.map { draft(for: $0) }
            }
            .onChange(of: selectedMealType) { _, _ in
                seededSuggestion = seededSuggestion.map { $0.retargeted(to: selectedMealType) }
                refreshHistoryInsights()
                refreshMacroGapRecommendations()
            }
            .onChange(of: selectedGapMacro) { _, _ in refreshMacroGapRecommendations() }
            .onChange(of: allFoodItems.count) { _, _ in refreshMacroGapRecommendations() }
            .onChange(of: allLogEntries.count) { _, _ in
                // While the undo toast shows, keep the suggestion rows where they
                // are: a just-logged food would otherwise vanish from "Oft zum …"
                // and slide the next food under the user's finger.
                if undoNotice == nil { refreshHistoryInsights() }
                refreshMacroGapRecommendations()
                refreshRecentScores()
            }
            .onChange(of: undoNotice?.id) { _, id in
                if id == nil { refreshHistoryInsights() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                        .accessibilityIdentifier("addfood.done")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let notice = undoNotice {
                    UndoAddToast(message: notice.message, onUndo: undoLastLog)
                        .id(notice.id)
                }
            }
            .sheet(isPresented: $showNewFoodItem, onDismiss: {
                // Chain the new-food form into its portion picker only after the
                // first sheet has fully left the hierarchy.
                if let pending = pendingPortionRoute {
                    pendingPortionRoute = nil
                    portionPickerRoute = pending
                }
            }) {
                NewFoodItemView(initialName: newFoodInitialName, initialBarcode: newFoodBarcode) { item in
                    pendingPortionRoute = .food(item)
                }
            }
            .sheet(item: $portionPickerRoute) { route in
                switch route {
                case .food(let item):
                    PortionPickerView(
                        foodItem: item,
                        mealType: selectedMealType,
                        date: date,
                        initialSelection: rememberedSelection(for: item),
                        onPrepare: { logFromPicker($0) }
                    ) {
                        portionPickerRoute = nil
                    }
                case .catalog(let food):
                    PortionPickerView(
                        foodItem: viewModel.makeFoodItem(from: food),
                        mealType: selectedMealType,
                        date: date,
                        catalogFood: food,
                        onPrepare: { logFromPicker($0) }
                    ) {
                        portionPickerRoute = nil
                    }
                case .product(let product):
                    OFFPortionPickerView(
                        product: product,
                        mealType: selectedMealType,
                        date: date,
                        viewModel: viewModel,
                        onPrepare: { logFromPicker($0) }
                    ) { loggedKcal in
                        portionPickerRoute = nil
                        if isScanning {
                            // Multi-scan: stay on the scanner and confirm via toast
                            // so the next package can be scanned right away.
                            scanSuccess = ScanSuccess(name: product.displayName, kcal: Int(loggedKcal.rounded()))
                            Task {
                                try? await Task.sleep(for: .seconds(1.8))
                                scanSuccess = nil
                            }
                        }
                    }
                }
            }
            .onChange(of: networkMonitor.isConnected) {
                viewModel.triggerOFFSearch(isConnected: networkMonitor.isConnected, localItems: allFoodItems)
            }
            .sheet(item: $editingItem) { item in
                FoodItemDetailView(item: item)
            }
            .sheet(item: $deleteConfirmItem) { item in
                ConfirmSheet(
                    title: "Lebensmittel löschen?",
                    message: "\u{201E}\(item.name)\u{201C} wird dauerhaft aus deiner Sammlung entfernt. Bereits geloggte Einträge bleiben erhalten.",
                    actions: [
                        .init(label: "Löschen", role: .destructive) {
                            modelContext.delete(item)
                        },
                        .init(label: "Abbrechen", role: .neutral) {}
                    ]
                )
            }
            .alert("Lebensmittel konnten nicht hinzugefügt werden", isPresented: Binding(
                get: { commitError != nil },
                set: { if !$0 { commitError = nil } }
            )) {
                Button("OK", role: .cancel) { commitError = nil }
            } message: {
                Text(commitError ?? "Bitte versuche es erneut.")
            }
        }
    }
}

// MARK: - Add method navigation

/// Compact icon rail for the three add modes. Switches to a horizontal scroll
/// for accessibility Dynamic Type instead of crushing labels.
struct AddFoodModeBar: View {
    @Binding var selection: AddFoodTab
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private func button(for tab: AddFoodTab, flexible: Bool) -> some View {
        Button {
            selection = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(tab.rawValue)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .foregroundStyle(selection == tab ? Color.seaGlass : Color.textSecondary)
            .frame(maxWidth: flexible ? .infinity : nil, minHeight: 48)
            .frame(minWidth: flexible ? nil : 72)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.compact, style: .continuous)
                    .fill(selection == tab ? Color.seaGlass.opacity(0.13) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PremiumPressStyle())
        .accessibilityLabel(tab.accessibilityLabel)
        .accessibilityAddTraits(selection == tab ? .isSelected : [])
        .accessibilityIdentifier("addfood.mode.\(tab.rawValue)")
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(AddFoodTab.allCases, id: \.self) { button(for: $0, flexible: false) }
                }
            }
        } else {
            HStack(spacing: 4) {
                ForEach(AddFoodTab.allCases, id: \.self) { button(for: $0, flexible: true) }
            }
        }
    }
}

// MARK: - History

struct FoodHistoryView: View {
    let mealType: MealType
    let date: Date
    let logEntries: [LogEntry]
    let allFoodItems: [FoodItem]
    let previousMeal: MealLogSnapshot?
    let suggestedCombo: SuggestedCombo?
    let suggestions: [MealFoodSuggestion]
    /// Foods logged moments ago; their rows briefly show a checkmark.
    let justLoggedKeys: Set<String>
    let onSelectFoodItem: (FoodItem) -> Void
    let onRepeatLog: (LogEntry) -> Void
    let onQuickLog: (FoodItem) -> Void
    let onRepeatMeal: (MealLogSnapshot) -> Void
    let onLogCombo: (SuggestedCombo) -> Void
    let onEditItem: (FoodItem) -> Void
    let onDeleteItem: (FoodItem) -> Void
    @State private var scope: FoodHistoryScope = .meal

    private var recentEntries: [LogEntry] {
        FoodDatabaseViewModel.recentLoggedEntries(
            logEntries,
            mealType: scope == .meal ? mealType : nil,
            limit: 50
        )
    }

    private var favorites: [FoodItem] {
        let mealEntries = logEntries.filter { $0.mealType == mealType }
        let latestById = mealEntries.reduce(into: [UUID: Date]()) { latest, entry in
            guard let id = entry.foodItem?.id else { return }
            latest[id] = max(latest[id] ?? .distantPast, entry.date)
        }
        return allFoodItems.filter(\.isFavorite).sorted { lhs, rhs in
            let l = latestById[lhs.id], r = latestById[rhs.id]
            if l != r { return (l ?? .distantPast) > (r ?? .distantPast) }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func isJustLogged(_ entry: LogEntry) -> Bool {
        guard let item = entry.foodItem else { return false }
        return justLoggedKeys.contains("\(mealType.rawValue)|food:\(item.id.uuidString)")
    }

    private var mealSectionTitle: String {
        "Zuletzt zum \(AddFoodSheet.shortLabel(mealType))"
    }

    private func previousMealTitle(_ snapshot: MealLogSnapshot) -> String {
        if Calendar.current.isDateInYesterday(snapshot.sourceDate) {
            return "\(AddFoodSheet.shortLabel(mealType)) von gestern"
        }
        return "Letztes \(AddFoodSheet.shortLabel(mealType))"
    }

    private func mealSummary(_ entries: [LogEntry]) -> String {
        guard let first = entries.first else { return "" }
        let more = entries.count > 1 ? " +\(entries.count - 1)" : ""
        let kcal = Int(entries.reduce(0) { $0 + $1.calories }.rounded())
        return "\(first.foodName)\(more) · \(kcal) kcal"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Verlauf filtern", selection: $scope) {
                ForEach(FoodHistoryScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityIdentifier("addfood.historyScope")

            List {
                if scope == .meal {
                    if let previousMeal {
                        Section("Schnell übernehmen") {
                            HistoryInsightRow(
                                icon: "arrow.uturn.backward.circle.fill",
                                title: previousMealTitle(previousMeal),
                                subtitle: mealSummary(previousMeal.entries),
                                actionLabel: "Übernehmen"
                            ) { onRepeatMeal(previousMeal) }
                            .accessibilityIdentifier("history.repeatPreviousMeal")
                        }
                    }

                    if let suggestedCombo {
                        Section("Passt oft zusammen") {
                            HistoryInsightRow(
                                icon: "sparkles",
                                title: suggestedCombo.foodNames.joined(separator: " + "),
                                subtitle: "\(suggestedCombo.count)× zum \(AddFoodSheet.shortLabel(mealType)) geloggt",
                                actionLabel: "Hinzufügen"
                            ) { onLogCombo(suggestedCombo) }
                            .accessibilityIdentifier("history.comboSuggestion")
                        }
                    }

                    if !suggestions.isEmpty {
                        Section("Oft zum \(AddFoodSheet.shortLabel(mealType))") {
                            ForEach(suggestions) { suggestion in
                                RecentLogRow(
                                    entry: suggestion.entry,
                                    onAdjust: suggestion.entry.foodItem.map { item in
                                        { onSelectFoodItem(item) }
                                    },
                                    onRepeat: { onRepeatLog(suggestion.entry) },
                                    isJustLogged: isJustLogged(suggestion.entry),
                                    contextText: "An \(suggestion.distinctDays) Tagen"
                                )
                            }
                        }
                    }
                }

                if scope == .favorites {
                    if favorites.isEmpty {
                        HistoryEmptyState(
                            icon: "star",
                            title: "Noch keine Favoriten",
                            message: "Markiere häufige Lebensmittel als Favorit, damit sie hier dauerhaft bereitstehen."
                        )
                    } else {
                        Section("Favoriten") {
                            ForEach(favorites) { item in
                                FoodItemRow(
                                    item: item,
                                    onQuickLog: { onQuickLog(item) },
                                    isJustLogged: justLoggedKeys.contains("\(mealType.rawValue)|food:\(item.id.uuidString)")
                                ) {
                                    onSelectFoodItem(item)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { onDeleteItem(item) } label: {
                                        Label("Löschen", systemImage: "trash")
                                    }
                                    Button { onEditItem(item) } label: {
                                        Label("Bearbeiten", systemImage: "pencil")
                                    }
                                    .tint(Color.seaGlass)
                                }
                            }
                        }
                    }
                } else if recentEntries.isEmpty {
                    HistoryEmptyState(
                        icon: "clock.arrow.circlepath",
                        title: "Noch nichts geloggt",
                        message: scope == .meal
                            ? "Für diese Mahlzeit gibt es noch keinen Verlauf."
                            : "Dein Verlauf erscheint nach dem ersten Log."
                    )
                } else {
                    Section(scope == .meal ? mealSectionTitle : "Alle zuletzt geloggten") {
                        ForEach(recentEntries) { entry in
                            RecentLogRow(
                                entry: entry,
                                onAdjust: entry.foodItem.map { item in { onSelectFoodItem(item) } },
                                onRepeat: { onRepeatLog(entry) },
                                isJustLogged: isJustLogged(entry)
                            )
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }
}

struct HistoryInsightRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let actionLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.seaGlass)
                    .frame(width: 36, height: 36)
                    .background(Color.seaGlass.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.appBody).foregroundStyle(Color.textPrimary).lineLimit(1)
                    Text(subtitle).font(.appCaption).foregroundStyle(Color.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(actionLabel)
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct HistoryEmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)
            Text(message)
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.vertical, 8)
    }
}

struct UndoAddToast: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.seaGlass)
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
            Spacer()
            Button("Rückgängig", action: onUndo)
                .font(.appBody.weight(.semibold))
                .foregroundStyle(Color.seaGlass)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Search

/// Ranked search results ("Treffer"). Shown only while the query is non-empty;
/// the field itself and the OFF trigger live in `AddFoodSheet`.
struct SearchFoodView: View {
    @Bindable var viewModel: FoodDatabaseViewModel
    let isConnected: Bool
    /// One seamless ranked list routes every source through here.
    let onSelectResult: (SearchResult) -> Void
    let onCreateNew: () -> Void
    /// One-tap log of a saved food's remembered serving (the trailing "+").
    let onQuickLog: (FoodItem) -> Void
    /// One-tap log of a catalog food's default serving.
    let onQuickLogCatalog: (GenericFood) -> Void
    let justLoggedKeys: Set<String>
    let mealType: MealType
    /// Stage 10A: edit/delete callbacks let parent present FoodItemDetailView
    /// and a ConfirmSheet — replacing the deleted Lebensmittel tab's flows.
    let onEditItem: (FoodItem) -> Void
    let onDeleteItem: (FoodItem) -> Void

    private func isJustLogged(_ result: SearchResult) -> Bool {
        switch result {
        case .local(let item): return justLoggedKeys.contains("\(mealType.rawValue)|food:\(item.id.uuidString)")
        case .generic(let food): return justLoggedKeys.contains("\(mealType.rawValue)|catalog:\(food.id)")
        case .off: return false
        }
    }

    private func quickAdd(for result: SearchResult) -> (() -> Void)? {
        switch result {
        case .local(let item): return { onQuickLog(item) }
        case .generic(let food): return { onQuickLogCatalog(food) }
        case .off: return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List {
                if !isConnected {
                    Label("Offline – gespeicherte Lebensmittel und Katalog verfügbar", systemImage: "wifi.slash")
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                        .listRowBackground(Color.seaGlassDim)
                }

                Section("Treffer") {
                    ForEach(viewModel.results) { result in
                        SearchResultRow(
                            result: result,
                            isJustLogged: isJustLogged(result),
                            onQuickAdd: quickAdd(for: result)
                        ) { onSelectResult(result) }
                    }
                    if viewModel.isSearchingOFF {
                        // Labelled loading so the wait reads as activity, not a freeze.
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Suche läuft…")
                                .font(.appCaption)
                                .foregroundStyle(Color.textSecondary)
                        }
                        OFFSkeletonRow()   // appended BELOW the instant local-first rows
                    } else if viewModel.results.isEmpty {
                        if let err = viewModel.offError {
                            Label(err, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Color.warningRed)
                                .font(.appCaption)
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Keine Treffer")
                                    .font(.appBody)
                                    .foregroundStyle(Color.textPrimary)
                                Text("Prüfe die Schreibweise oder lege das Lebensmittel selbst an.")
                                    .font(.appCaption)
                                    .foregroundStyle(Color.textSecondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                // "Neu anlegen" CTA — always visible (replaces the deleted
                // Lebensmittel tab's toolbar "+" + empty-state button).
                Section {
                    Button(action: onCreateNew) {
                        Label(
                            viewModel.searchText.isEmpty
                                ? "Neu anlegen"
                                : "Neu anlegen: \"\(viewModel.searchText)\"",
                            systemImage: "plus.circle"
                        )
                        .foregroundStyle(Color.seaGlass)
                    }
                }
            }
        }
    }
}

/// A real historical log snapshot. The row itself opens amount adjustment when
/// the underlying FoodItem still exists; the trailing button repeats exactly what
/// is printed, including snapshot-only Quick-Adds.
struct RecentLogRow: View {
    let entry: LogEntry
    let onAdjust: (() -> Void)?
    let onRepeat: () -> Void
    var isJustLogged: Bool = false
    var contextText: String? = nil

    private var quantityText: String {
        let value = PortionSource.formatQuantity(entry.servings)
        return "\(value) \(entry.servingLabel ?? "Portion")"
    }

    private var timeText: String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(entry.date) {
            day = "Heute"
        } else if calendar.isDateInYesterday(entry.date) {
            day = "Gestern"
        } else {
            day = entry.date.formatted(.dateTime.day().month(.abbreviated))
        }
        return "\(day), \(AddFoodSheet.shortLabel(entry.mealType))"
    }

    private var rowContent: some View {
        HStack(spacing: 10) {
            FoodThumbnail(foodName: entry.foodName, mealContext: entry.mealType, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.foodName)
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text("\(quantityText), \(Int(entry.calories.rounded())) kcal")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                Text(contextText ?? timeText)
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: 10) {
            if let onAdjust {
                Button(action: onAdjust) {
                    rowContent
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(entry.foodName), \(quantityText), \(Int(entry.calories.rounded())) Kilokalorien")
                .accessibilityHint("Menge anpassen")
            } else {
                rowContent
                    .accessibilityHidden(true)
            }

            Button(action: onRepeat) {
                Image(systemName: isJustLogged ? "checkmark.circle.fill" : "arrow.clockwise.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.seaGlass)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isJustLogged ? "\(entry.foodName) hinzugefügt" : "\(entry.foodName) hinzufügen")
            .accessibilityHint(isJustLogged ? "" : "Loggt \(quantityText) sofort.")
        }
        .padding(.vertical, 2)
    }
}

struct FoodItemRow: View {
    let item: FoodItem
    /// When set, a trailing + logs the food's remembered serving immediately.
    var onQuickLog: (() -> Void)? = nil
    var isJustLogged = false
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.appBody)
                        Text(item.compactRowSubtitle)
                            .font(.appCaption).foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    if item.isFavorite {
                        Image(systemName: "star.fill").foregroundStyle(Color.seaGlass).font(.appCaption)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textPrimary)

            if let onQuickLog {
                Button(action: onQuickLog) {
                    Image(systemName: isJustLogged ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.seaGlass)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isJustLogged ? "\(item.name) hinzugefügt" : "\(item.name) hinzufügen")
            }
        }
    }
}

/// Pulsing placeholder row shown while an OFF search is in flight.
struct OFFSkeletonRow: View {
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.themeBorder)
                .frame(width: 170, height: 12)
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.themeBorder.opacity(0.6))
                .frame(width: 90, height: 9)
        }
        .padding(.vertical, 4)
        .opacity(pulsing && !reduceMotion ? 0.45 : 1.0)
        .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulsing)
        .onAppear { pulsing = !reduceMotion }
        .onDisappear { pulsing = false }
        .accessibilityHidden(true)
    }
}

// MARK: - Quick Add

struct QuickAddView: View {
    let mealType: MealType
    let date: Date
    let onPrepare: ((FoodLogDraft) -> Void)?
    let onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var caloriesText: String = ""
    @State private var name: String = "Quick-Add"
    @State private var proteinText = ""
    @State private var carbsText = ""
    @State private var fatText = ""

    /// Parses localized decimal input and treats an empty optional field as nil.
    private func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    private var parsedCalories: Double? { number(caloriesText) }
    private var macroInputsAreValid: Bool {
        [proteinText, carbsText, fatText].allSatisfy { text in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || (number(trimmed).map { $0 >= 0 } == true)
        }
    }
    private var canSubmit: Bool { (parsedCalories ?? 0) > 0 && macroInputsAreValid }

    var body: some View {
        Form {
            Section("Name (optional)") {
                TextField("Beschreibung", text: $name)
                    .accessibilityIdentifier("quickadd.name")
            }
            Section("Kalorien") {
                TextField("0", text: $caloriesText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("quickadd.kcal")
                Text("kcal").font(.appHeadline).foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity)
            }
            Section("Makros (optional)") {
                HStack {
                    Text("Protein")
                    Spacer()
                    TextField("0", text: $proteinText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("quickadd.protein")
                    Text("g").foregroundStyle(Color.textSecondary)
                }
                HStack {
                    Text("Kohlenhydrate")
                    Spacer()
                    TextField("0", text: $carbsText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("quickadd.carbs")
                    Text("g").foregroundStyle(Color.textSecondary)
                }
                HStack {
                    Text("Fett")
                    Spacer()
                    TextField("0", text: $fatText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("quickadd.fat")
                    Text("g").foregroundStyle(Color.textSecondary)
                }
                if !macroInputsAreValid {
                    Label("Bitte nur Werte ab 0 eingeben", systemImage: "exclamationmark.circle")
                        .font(.appCaption)
                        .foregroundStyle(Color.warningRed)
                }
            }
            Button("Hinzufügen") {
                guard let kcal = parsedCalories, kcal > 0, macroInputsAreValid else { return }
                // The name field is optional and pre-filled with "Quick-Add"; a user
                // who clears it would otherwise log a blank-titled row on Home.
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let draft = FoodLogDraft(
                    foodName: trimmed.isEmpty ? "Quick-Add" : trimmed,
                    servings: 1,
                    servingLabel: nil,
                    calories: kcal,
                    protein: number(proteinText),
                    carbs: number(carbsText),
                    fat: number(fatText),
                    mealType: mealType,
                    date: date
                )
                if let onPrepare {
                    onPrepare(draft)
                } else {
                    FoodLogger.logBatch(
                        [draft],
                        context: modelContext,
                        healthKit: healthKitService,
                        settings: modelContext.ensuredUserSettings(from: settings)
                    )
                }
                let gen = UIImpactFeedbackGenerator(style: .medium)
                gen.impactOccurred()
                onDone()
            }
            // Mirror the action's `kcal > 0` guard exactly, so a non-positive value
            // (e.g. a pasted "-50") disables the button instead of a dead no-op tap.
            .disabled(!canSubmit)
            // Match the app accent — inside this Form the button fell back to the
            // system tint and rendered orange, the only off-brand button in the app.
            .tint(Color.seaGlass)
            .foregroundStyle(canSubmit ? Color.seaGlass : Color.textTertiary)
        }
    }
}

// MARK: - Portion Picker (local FoodItem)

struct PortionPickerView: View {
    let foodItem: FoodItem
    let catalogFood: GenericFood?
    let mealType: MealType
    let date: Date
    let onPrepare: ((FoodLogDraft) -> Void)?
    let onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var selection: PortionSelection

    init(
        foodItem: FoodItem,
        mealType: MealType,
        date: Date,
        initialSelection: (optionIndex: Int, quantity: Double)? = nil,
        catalogFood: GenericFood? = nil,
        onPrepare: ((FoodLogDraft) -> Void)? = nil,
        onDone: @escaping () -> Void
    ) {
        self.foodItem = foodItem
        self.catalogFood = catalogFood
        self.mealType = mealType
        self.date = date
        self.onPrepare = onPrepare
        self.onDone = onDone
        // Seed the opening selection at frame 0 so the picker never starts mid-conversion
        // (which produced the "0.125 Handvoll" default when seeded racily in onAppear).
        // When a remembered last-used portion is supplied, open pre-filled at it instead.
        let src = PortionSource(foodItem: foodItem)
        let seed = initialSelection ?? (src.defaultServingIndex, src.defaultQuantity)
        _selection = State(initialValue: PortionSelection(
            optionIndex: seed.optionIndex,
            quantity: seed.quantity
        ))
    }

    private var source: PortionSource { PortionSource(foodItem: foodItem) }
    private var resolvedGrams: Double {
        source.option(at: selection.optionIndex).gramEquivalent * selection.quantity
    }
    private var totals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(grams: resolvedGrams)
    }
    private var isValid: Bool { selection.quantity > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(foodItem.name).font(.appHeadline)
                        Text("100 \(source.baseUnit) = \(Int(source.caloriesPer100)) kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        FoodDataInfoView(info: SearchResult.local(foodItem).dataInfo)
                        if let microLine = MicroSummaryLine.text(
                            sugar: foodItem.sugarPer100, fiber: foodItem.fiberPer100, salt: foodItem.saltPer100
                        ) {
                            Text(microLine)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .premiumCard()

                    PortionPickerCard(source: source, selection: $selection)
                        .padding(16)
                        .premiumCard()
                }
                .padding(16)
            }
            .navigationTitle("Portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") {
                        guard isValid else { return }
                        let opt = source.option(at: selection.optionIndex)
                        let t = totals
                        let m = source.micros(grams: resolvedGrams)
                        let draft = FoodLogDraft(
                            foodItem: catalogFood == nil ? foodItem : nil,
                            catalogFood: catalogFood,
                            foodName: foodItem.name,
                            servings: selection.quantity,
                            servingLabel: opt.name,
                            calories: t.kcal,
                            protein: t.protein,
                            carbs: t.carbs,
                            fat: t.fat,
                            sugar: m.sugar,
                            fiber: m.fiber,
                            salt: m.salt,
                            mealType: mealType,
                            date: date
                        )
                        if let onPrepare {
                            onPrepare(draft)
                        } else {
                            FoodLogger.logBatch(
                                [draft],
                                context: modelContext,
                                healthKit: healthKitService,
                                settings: modelContext.ensuredUserSettings(from: settings)
                            )
                        }
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        dismiss()
                        onDone()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}

// MARK: - OFF Portion Picker

struct OFFPortionPickerView: View {
    let product: OFFProduct
    let mealType: MealType
    let date: Date
    let viewModel: FoodDatabaseViewModel
    let onPrepare: ((FoodLogDraft) -> Void)?
    /// Called after adding a portion with its kcal (drives the scanner's
    /// multi-scan selection toast). Cancelling never invokes this.
    let onDone: (Double) -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var selection: PortionSelection

    init(
        product: OFFProduct,
        mealType: MealType,
        date: Date,
        viewModel: FoodDatabaseViewModel,
        initialSelection: (optionIndex: Int, quantity: Double)? = nil,
        onPrepare: ((FoodLogDraft) -> Void)? = nil,
        onDone: @escaping (Double) -> Void
    ) {
        self.product = product
        self.mealType = mealType
        self.date = date
        self.viewModel = viewModel
        self.onPrepare = onPrepare
        self.onDone = onDone
        // Seed at frame 0 (see PortionPickerView) to avoid the racy "0.125" opening default.
        let src = PortionSource(offProduct: product)
        let seed = initialSelection ?? (src.defaultServingIndex, src.defaultQuantity)
        _selection = State(initialValue: PortionSelection(optionIndex: seed.optionIndex, quantity: seed.quantity))
    }

    private var source: PortionSource { PortionSource(offProduct: product) }
    private var resolvedGrams: Double {
        source.option(at: selection.optionIndex).gramEquivalent * selection.quantity
    }
    private var totals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(grams: resolvedGrams)
    }
    private var isValid: Bool { selection.quantity > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(product.displayName).font(.appHeadline)
                        Text("100 \(source.baseUnit) = \(Int(source.caloriesPer100)) kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        FoodDataInfoView(info: SearchResult.off(product).dataInfo)
                        if let microLine = MicroSummaryLine.text(
                            sugar: product.sugarPer100g, fiber: product.fiberPer100g, salt: product.saltPer100g
                        ) {
                            Text(microLine)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .premiumCard()

                    PortionPickerCard(source: source, selection: $selection)
                        .padding(16)
                        .premiumCard()
                }
                .padding(16)
            }
            .navigationTitle("Portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") {
                        guard isValid else { return }
                        let opt = source.option(at: selection.optionIndex)
                        let t = totals
                        let m = source.micros(grams: resolvedGrams)
                        let draft = FoodLogDraft(
                            offProduct: product,
                            foodName: product.displayName,
                            servings: selection.quantity,
                            servingLabel: opt.name,
                            calories: t.kcal,
                            protein: t.protein,
                            carbs: t.carbs,
                            fat: t.fat,
                            sugar: m.sugar,
                            fiber: m.fiber,
                            salt: m.salt,
                            mealType: mealType,
                            date: date
                        )
                        if let onPrepare {
                            onPrepare(draft)
                        } else {
                            FoodLogger.logBatch(
                                [draft],
                                context: modelContext,
                                healthKit: healthKitService,
                                settings: modelContext.ensuredUserSettings(from: settings)
                            )
                        }
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        dismiss()
                        onDone(t.kcal)
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}

struct FoodDataInfoView: View {
    let info: FoodDataInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(info.label) · \(info.detail)")
                .font(.appCaption)
                .foregroundStyle(info.label == "Quelle fehlt" || info.label == "Prüfung offen" ? Color.warningRed : Color.textSecondary)
            Text(info.availableOffline ? "Offline verfügbar" : "Für neue Suchen Internet nötig")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
            if let missing = info.missingNutrients {
                Label(missing, systemImage: "exclamationmark.triangle.fill")
                    .font(.appCaption)
                    .foregroundStyle(Color.warningRed)
            }
            if let note = info.note {
                Text(note).font(.appCaption).foregroundStyle(Color.textSecondary)
            }
            if let url = info.sourceURL {
                Link(info.label == "Schätzwert" ? "Rezeptur öffnen" : "Quelle öffnen", destination: url)
                    .font(.appCaption)
            }
        }
        .padding(.top, 6)
    }
}

/// Maps a broad food category to one restrained SF Symbol. Generic category
/// symbols avoid misleading specifics (the former strawberry represented every fruit).
enum FoodIcon {
    static func symbol(category: String?) -> String {
        switch category {
        case "fruit":     return "leaf.fill"
        case "vegetable": return "carrot.fill"
        case "grain":     return "circle.grid.cross.fill"
        case "dairy":     return "drop.fill"
        case "fish":      return "fish.fill"
        case "egg":       return "oval.portrait.fill"
        case "nuts":      return "leaf.circle.fill"
        case "drink":     return "cup.and.saucer.fill"
        default:          return "fork.knife"
        }
    }
}

/// One seamless result row — identical styling for every source. ★ only for favorites.
struct SearchResultRow: View {
    let result: SearchResult
    var isJustLogged = false
    var onQuickAdd: (() -> Void)? = nil
    let onTap: () -> Void

    private var icon: String {
        switch result {
        case .generic(let g): return FoodIcon.symbol(category: g.category)
        case .local:          return FoodIcon.symbol(category: nil)
        case .off:            return FoodIcon.symbol(category: nil)
        }
    }
    private var kcalPer100: Int {
        switch result {
        case .generic(let g): return Int(g.kcal)
        case .local(let f):   return Int(f.caloriesPer100)
        case .off(let p):     return Int(p.caloriesPer100g)
        }
    }
    private var isFavorite: Bool { if case .local(let f) = result { return f.isFavorite }; return false }

    private var rowContent: some View {
        HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.seaGlass)
                    .frame(width: 34, height: 34)
                    .background(Color.seaGlass.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.displayName).font(.appBody)
                    Text("\(kcalPer100.formatted()) kcal / 100 \(result.baseUnit)")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                    Text("\(result.dataInfo.label) · \(result.dataInfo.availableOffline ? "Offline" : "Online")")
                        .font(.appCaption)
                        .foregroundStyle(result.dataInfo.label == "Quelle fehlt" || result.dataInfo.label == "Prüfung offen" ? Color.warningRed : Color.textTertiary)
                }
                Spacer()
                if isFavorite { Image(systemName: "star.fill").foregroundStyle(Color.seaGlass).font(.appCaption) }
        }
        .contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) { rowContent }
                .buttonStyle(.plain)
                .foregroundStyle(Color.textPrimary)

            if let onQuickAdd {
                Button(action: onQuickAdd) {
                    Image(systemName: isJustLogged ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.seaGlass)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isJustLogged ? "\(result.displayName) hinzugefügt" : "\(result.displayName) hinzufügen")
            } else {
                Image(systemName: "chevron.right")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("search.result.\(result.displayName)")
    }
}

/// Brief confirmation banner after a scanned product was logged — keeps the
/// multi-scan loop tight: scan → portion → toast → next scan.
struct ScanSuccessToast: View {
    let name: String
    let kcal: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.seaGlass)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text("\(kcal) kcal hinzugefügt")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
}
