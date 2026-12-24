import SwiftUI
import SwiftData

/// Four modes. Search is the landing view: with an empty query it shows the
/// history and suggestions, typing turns it into the ranked search. The barcode
/// scanner lives as a button inside the search field.
enum AddFoodTab: String, CaseIterable {
    case search = "Suchen"
    case sentence = "Satz"
    case quickAdd = "Schnell"
    case recipe = "Mahlzeiten"

    var icon: String {
        switch self {
        case .search:   return "magnifyingglass"
        case .sentence: return "text.bubble.fill"
        case .quickAdd: return "bolt.fill"
        case .recipe:   return "fork.knife"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .search: return "Lebensmittel suchen"
        case .sentence: return "Mahlzeit in einem Satz beschreiben"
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
    /// Entries an undo has not just deleted; a stale @Query array can still
    /// hold deleted models for a frame, and touching them traps in SwiftData.
    private var liveLogEntries: [LogEntry] {
        allLogEntries.filter { !$0.isDeleted && $0.modelContext != nil }
    }
    @State private var viewModel = FoodDatabaseViewModel()
    @State private var activeTab: AddFoodTab
    /// Kept here so the text survives a look at another mode.
    @State private var sentenceText = ""
    @State private var showNewFoodItem = false
    @State private var newFoodInitialName = ""
    @State private var newFoodBarcode: String?
    /// The "Etikett" shortcut opens the form straight into the label camera.
    @State private var newFoodStartsWithLabel = false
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
        let kcal: Double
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
        let remembered = liveLogEntries.first {
            $0.foodItem?.id == item.id && $0.mealType == selectedMealType
        } ?? liveLogEntries.first { $0.foodItem?.id == item.id }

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
            liveLogEntries.filter { $0.createdAt >= cutoff },
            now: Date()
        )
        viewModel.recentItemIds = Set(scores.filter { $0.value > 0 }.keys)
    }

    /// Rebuild the relatively expensive groupings only when the observed history
    /// changes or the user switches meal slots, not on every SwiftUI body update.
    private func refreshHistoryInsights() {
        let mealAlreadyFilled = liveLogEntries.contains {
            DateHelper.isSameDay($0.date, date) && $0.mealType == selectedMealType
        }
        let previousMeal = mealAlreadyFilled ? nil : FoodDatabaseViewModel.mostRecentMeal(
            before: date,
            mealType: selectedMealType,
            from: liveLogEntries
        )
        let suggestedCombo = RecipeSuggestionService.detectCombos(from: liveLogEntries, windowDays: 42)
            .filter { $0.typicalMeal == selectedMealType }
            .max { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count < rhs.count }
                return lhs.lastSeen < rhs.lastSeen
            }
        let suggestions = FoodDatabaseViewModel.foodSuggestions(
            for: selectedMealType,
            on: date,
            from: liveLogEntries,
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
        // Bundled DACH products resolve instantly, even offline.
        if let packed = OfflineProductPack.shared.lookup(barcode: barcode) {
            portionPickerRoute = .product(packed)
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
                                                    + "\(Energy.text(recommendation.draft.calories))"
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
            let kcal = seededSuggestion.reduce(0) { $0 + $1.calories }
            HistoryInsightRow(
                icon: "sparkles",
                title: seededSuggestion.map(\.foodName).joined(separator: " + "),
                subtitle: "Vorschlag · \(Energy.text(kcal))",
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

            if MealSentenceParser.looksLikeMeal(viewModel.searchText) {
                Button {
                    sentenceText = viewModel.searchText
                    viewModel.clearSearch()
                    activeTab = .sentence
                } label: {
                    HStack(spacing: AppSpacing.xs) {
                        Image(systemName: "text.bubble.fill")
                        Text("Als ganze Mahlzeit eintragen")
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    }
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.seaGlassOnTint)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Color.seaGlassDim, in: RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous))
                }
                .buttonStyle(PremiumPressStyle())
                .padding(.horizontal, AppSpacing.md)
                .padding(.bottom, AppSpacing.xs)
                .accessibilityIdentifier("addfood.asSentence")
            }

            if viewModel.searchText.isEmpty {
                FoodHistoryView(
                    mealType: selectedMealType,
                    date: date,
                    logEntries: liveLogEntries,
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
                        newFoodStartsWithLabel = false
                        showNewFoodItem = true
                    },
                    onScanBarcode: { isScanning = true },
                    onScanLabel: {
                        newFoodInitialName = viewModel.searchText
                        newFoodBarcode = nil
                        newFoodStartsWithLabel = true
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
                    get: {
                        isScanning
                            && portionPickerRoute == nil
                            && pendingPortionRoute == nil
                            && !showScanNotFound
                            && !presentManualFoodAfterScanNotFound
                            && !showNewFoodItem
                            && scanErrorMessage == nil
                    },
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
                    message: "Dieser Barcode ist nicht in der Datenbank. Leg das Lebensmittel an, die Nährwerte kannst du direkt von der Packung abfotografieren.",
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
                MealChipPicker(selection: $selectedMealType)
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
                    case .sentence:
                        MealSentenceView(
                            text: $sentenceText,
                            mealType: selectedMealType,
                            date: date,
                            foodItems: allFoodItems,
                            recentIds: viewModel.recentItemIds,
                            remembered: { item, meal in
                                FoodLogger.mostRecentEntry(for: item, mealType: meal, in: modelContext)
                                    .map { ($0.servings, $0.servingLabel) }
                            },
                            onLog: { drafts, message in logNow(drafts, message: message) },
                            onSearch: { query in
                                viewModel.searchText = query
                                activeTab = .search
                            }
                        )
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
            .background(Color.bgPrimary)
            .navigationTitle("Essen loggen")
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
            .onChange(of: allFoodItems.count) { _, _ in
                refreshMacroGapRecommendations()
                if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    viewModel.recomputeLocalFirst(localItems: allFoodItems)
                }
            }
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
                ToolbarItem(placement: .primaryAction) {
                    SheetBudgetPill(date: date)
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
                NewFoodItemView(initialName: newFoodInitialName, initialBarcode: newFoodBarcode,
                                startWithLabelScan: newFoodStartsWithLabel) { item in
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
                            scanSuccess = ScanSuccess(name: product.displayName, kcal: loggedKcal)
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
            // A query typed during the first second after launch ran before the
            // bundled product pack finished decoding: fill those results in now.
            .onReceive(NotificationCenter.default.publisher(for: .gfOfflinePackLoaded)) { _ in
                viewModel.recomputeLocalFirst(localItems: allFoodItems)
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
                            try? modelContext.save()
                            if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                viewModel.recomputeLocalFirst(localItems: allFoodItems.filter { $0.id != item.id })
                            }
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
