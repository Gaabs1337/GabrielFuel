import SwiftUI
import SwiftData

enum AddFoodTab: String, CaseIterable {
    case search = "Suche"
    case barcode = "Barcode"
    case quickAdd = "Quick-Add"
    case recipe = "Mahlzeit"
}

struct AddFoodSheet: View {
    private enum PortionPickerRoute: Identifiable {
        case food(FoodItem)
        case product(OFFProduct)

        var id: String {
            switch self {
            case .food(let item):       return "food:\(item.id.uuidString)"
            case .product(let product): return "off:\(product.offId ?? product.barcode ?? product.displayName)"
            }
        }
    }

    let date: Date
    /// Seeded from the init param (FAB = time-based, meal row = that slot) but
    /// changeable inside the sheet via the top segmented picker, so every log
    /// path can be redirected to any slot (e.g. Snacks) before logging.
    @State private var selectedMealType: MealType
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allFoodItems: [FoodItem]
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
    /// Multi-scan flow: after logging a scanned product the sheet stays on the
    /// scanner (ready for the next package) and this toast confirms what landed.
    @State private var scanSuccess: ScanSuccess?

    struct ScanSuccess: Equatable {
        let name: String
        let kcal: Int
    }
    /// Stage 10A: search-row swipe actions surface the food-management flows
    /// that used to live in the deleted Lebensmittel tab.
    @State private var editingItem: FoodItem?
    @State private var deleteConfirmItem: FoodItem?
    @EnvironmentObject private var networkMonitor: NetworkMonitor
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]

    init(mealType: MealType, date: Date, initialTab: AddFoodTab = .search) {
        self.date = date
        self._selectedMealType = State(initialValue: mealType)
        self._activeTab = State(initialValue: initialTab)
    }

    static func shortLabel(_ m: MealType) -> String {
        switch m {
        case .breakfast: return "Frühstück"
        case .lunch:     return "Mittag"
        case .dinner:    return "Abend"
        case .snack:     return "Snacks"
        }
    }

    /// One-tap log of an item's portion. Seeds from the food's most recent prior
    /// log (the quantity + unit the user last chose) so a repeat log lands at the
    /// real last portion. Falls back to the default serving — named portions log
    /// 1×; the g/ml base unit defaults to 100 (matching the picker's placeholder),
    /// since "1 g" would be meaningless — when there is no prior entry.
    private func quickLog(_ item: FoodItem) {
        let source = PortionSource(foodItem: item)
        let optionIndex: Int
        let qty: Double
        if let last = FoodLogger.mostRecentEntry(for: item, in: modelContext) {
            (optionIndex, qty) = source.selection(forLastServings: last.servings, label: last.servingLabel)
        } else {
            optionIndex = item.defaultServingIndex
            qty = source.option(at: item.defaultServingIndex).gramEquivalent == 1 ? 100 : 1
        }
        let opt = source.option(at: optionIndex)
        let t = source.totals(grams: opt.gramEquivalent * qty)
        let m = source.micros(grams: opt.gramEquivalent * qty)
        FoodLogger.log(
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
            date: date,
            context: modelContext,
            healthKit: healthKitService,
            settings: modelContext.ensuredUserSettings(from: settings)
        )
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismiss()
    }

    /// Resolves a scanned barcode against OFF. Distinguishes "doesn't exist"
    /// (offer manual entry) from transient failures (rate-limit, server down,
    /// offline) and keeps the lookup cancellable from the scanner overlay.
    private func handleBarcodeScan(_ barcode: String) {
        if let local = viewModel.localItem(barcode: barcode, context: modelContext) {
            portionPickerRoute = .food(local)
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
                    guard activeTab == .barcode else { return }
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
                    guard activeTab == .barcode else { return }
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
                .padding(.top, 8)

                Picker("Eingabemethode", selection: $activeTab) {
                    ForEach(AddFoodTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("addfood.methodPicker")
                .padding()

                switch activeTab {
                case .search:
                    SearchFoodView(
                        viewModel: viewModel,
                        allFoodItems: allFoodItems,
                        isConnected: networkMonitor.isConnected,
                        onSelectFoodItem: { item in
                            portionPickerRoute = .food(item)
                        },
                        onSelectResult: { result in
                            switch result {
                            case .generic(let food):
                                // Materialize the catalog food, then present the local
                                // portion picker exactly like an existing local item.
                                let item = viewModel.createFoodItem(from: food, context: modelContext)
                                portionPickerRoute = .food(item)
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
                        onEditItem: { item in editingItem = item },
                        onDeleteItem: { item in deleteConfirmItem = item }
                    )
                case .barcode:
                    BarcodeScannerView(
                        onScan: { barcode in handleBarcodeScan(barcode) },
                        isActive: Binding(
                            get: { activeTab == .barcode && portionPickerRoute == nil && !showScanNotFound && !showNewFoodItem && scanErrorMessage == nil },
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
                case .quickAdd:
                    QuickAddView(mealType: selectedMealType, date: date) {
                        dismiss()
                    }
                case .recipe:
                    RecipeListView(logContext: (selectedMealType, date), onLogged: {
                        dismiss()
                    })
                }
            }
            .navigationTitle("Lebensmittel hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            // Leaving the Barcode tab abandons any in-flight lookup — its
            // continuation must never fire into another tab's UI state.
            .onChange(of: activeTab) { _, newTab in
                if newTab != .barcode {
                    lookupTask?.cancel()
                    lookupTask = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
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
                    // Pre-fill the picker from the food's last-used portion when one exists.
                    let remembered = FoodLogger.mostRecentEntry(for: item, in: modelContext).map {
                        PortionSource(foodItem: item).selection(forLastServings: $0.servings, label: $0.servingLabel)
                    }
                    PortionPickerView(foodItem: item, mealType: selectedMealType, date: date, initialSelection: remembered) {
                        dismiss()
                    }
                case .product(let product):
                    OFFPortionPickerView(
                        product: product,
                        mealType: selectedMealType,
                        date: date,
                        viewModel: viewModel
                    ) { loggedKcal in
                        if activeTab == .barcode {
                            // Multi-scan: stay on the scanner, confirm via toast, and
                            // arm the session for the next package.
                            portionPickerRoute = nil
                            scanSuccess = ScanSuccess(name: product.displayName, kcal: Int(loggedKcal.rounded()))
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            Task {
                                try? await Task.sleep(for: .seconds(1.8))
                                scanSuccess = nil
                            }
                        } else {
                            dismiss()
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
        }
    }
}

// MARK: - Search

struct SearchFoodView: View {
    @Bindable var viewModel: FoodDatabaseViewModel
    let allFoodItems: [FoodItem]
    /// Recent log history (newest first) drives the frequency+recency ranking of
    /// "Zuletzt verwendet" and the `isRecent` boost in the merged search reranker.
    /// Windowed to the last ~14 days — only that window feeds the recency scoring,
    /// so fetching the full history every render was wasted work.
    @Query private var logEntries: [LogEntry]
    let isConnected: Bool
    let onSelectFoodItem: (FoodItem) -> Void
    /// One seamless ranked list ("Treffer") routes every source through here.
    let onSelectResult: (SearchResult) -> Void
    let onCreateNew: () -> Void
    /// One-tap log of an item's default serving (the trailing "+").
    let onQuickLog: (FoodItem) -> Void
    /// Stage 10A: edit/delete callbacks let parent present FoodItemDetailView
    /// and a ConfirmSheet — replacing the deleted Lebensmittel tab's flows.
    let onEditItem: (FoodItem) -> Void
    let onDeleteItem: (FoodItem) -> Void

    init(
        viewModel: FoodDatabaseViewModel,
        allFoodItems: [FoodItem],
        isConnected: Bool,
        onSelectFoodItem: @escaping (FoodItem) -> Void,
        onSelectResult: @escaping (SearchResult) -> Void,
        onCreateNew: @escaping () -> Void,
        onQuickLog: @escaping (FoodItem) -> Void,
        onEditItem: @escaping (FoodItem) -> Void,
        onDeleteItem: @escaping (FoodItem) -> Void
    ) {
        self.viewModel = viewModel
        self.allFoodItems = allFoodItems
        self.isConnected = isConnected
        self.onSelectFoodItem = onSelectFoodItem
        self.onSelectResult = onSelectResult
        self.onCreateNew = onCreateNew
        self.onQuickLog = onQuickLog
        self.onEditItem = onEditItem
        self.onDeleteItem = onDeleteItem
        // Window the query to the last ~14 days (the recency-scoring window) so we
        // don't load the entire log history every render. The cutoff is captured as a
        // constant here so the #Predicate stays self-contained.
        let cutoff = Calendar.current.date(byAdding: .day, value: -14, to: Date()) ?? .distantPast
        _logEntries = Query(
            filter: #Predicate<LogEntry> { $0.createdAt >= cutoff },
            sort: \LogEntry.createdAt,
            order: .reverse
        )
    }

    /// Frequency+recency score per FoodItem id from the recent log window.
    /// Memoized: recomputed only on appear and when the log set changes (not on every
    /// render/keystroke). Drives the recents sort and the reranker's `recentItemIds`.
    @State private var recentScores: [UUID: Double] = [:]

    /// Recompute the memoized scores once (single `now`) and re-seed the reranker ids.
    private func refreshRecentScores() {
        let scores = FoodDatabaseViewModel.recentLogScores(logEntries, now: Date())
        recentScores = scores
        viewModel.recentItemIds = Set(scores.filter { $0.value > 0 }.keys)
    }

    var body: some View {
        VStack(spacing: 0) {
            SearchField(text: $viewModel.searchText, placeholder: "Lebensmittel suchen…", fieldIdentifier: "addfood.search")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

            List {
                if !isConnected {
                    Label("Offline – nur gespeicherte Lebensmittel", systemImage: "wifi.slash")
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                        .listRowBackground(Color.seaGlassDim)
                }

                if viewModel.searchText.isEmpty {
                    Section("Zuletzt verwendet") {
                        ForEach(viewModel.recentItems(from: allFoodItems, scores: recentScores)) { item in
                            FoodItemRow(item: item, onQuickLog: { onQuickLog(item) }) { onSelectFoodItem(item) }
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

                    Section("Favoriten") {
                        ForEach(viewModel.favorites(from: allFoodItems)) { item in
                            FoodItemRow(item: item, onQuickLog: { onQuickLog(item) }) { onSelectFoodItem(item) }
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
                } else {
                    Section("Treffer") {
                        ForEach(viewModel.results) { result in
                            SearchResultRow(result: result) { onSelectResult(result) }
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
                        } else if viewModel.results.isEmpty, let err = viewModel.offError {
                            Text(err).foregroundStyle(Color.warningRed).font(.appCaption)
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
        .onAppear {
            // Compute the memoized scores once and seed the recency boost so the very
            // first search already uses it.
            refreshRecentScores()
        }
        .onChange(of: logEntries.count) {
            // A log made earlier in this sheet can shift recents — recompute once.
            refreshRecentScores()
        }
        .onChange(of: viewModel.searchText) {
            viewModel.triggerOFFSearch(isConnected: isConnected, localItems: allFoodItems)
        }
    }
}

struct FoodItemRow: View {
    let item: FoodItem
    /// When set, a trailing "+" logs the item's default serving in one tap.
    var onQuickLog: (() -> Void)? = nil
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
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.seaGlass)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(item.name) sofort loggen")
            }
        }
    }
}

/// Pulsing placeholder row shown while an OFF search is in flight.
struct OFFSkeletonRow: View {
    @State private var pulsing = false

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
        .opacity(pulsing ? 0.45 : 1.0)
        .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulsing)
        .onAppear { pulsing = true }
        .accessibilityHidden(true)
    }
}

// MARK: - Quick Add

struct QuickAddView: View {
    let mealType: MealType
    let date: Date
    let onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var caloriesText: String = ""
    @State private var name: String = "Quick-Add"
    @State private var proteinText = ""
    @State private var carbsText = ""
    @State private var fatText = ""

    /// Parses an optional gram field, tolerating a comma decimal separator.
    private func g(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        Form {
            Section("Name (optional)") {
                TextField("Beschreibung", text: $name)
                    .accessibilityIdentifier("quickadd.name")
            }
            Section("Kalorien") {
                TextField("0", text: $caloriesText)
                    .keyboardType(.numberPad)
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
            }
            Button("Hinzufügen") {
                guard let kcal = Double(caloriesText), kcal > 0 else { return }
                // The name field is optional and pre-filled with "Quick-Add"; a user
                // who clears it would otherwise log a blank-titled row on Home.
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                FoodLogger.log(
                    foodName: trimmed.isEmpty ? "Quick-Add" : trimmed,
                    servings: 1,
                    servingLabel: nil,
                    calories: kcal,
                    protein: g(proteinText),
                    carbs: g(carbsText),
                    fat: g(fatText),
                    mealType: mealType,
                    date: date,
                    context: modelContext,
                    healthKit: healthKitService,
                    settings: modelContext.ensuredUserSettings(from: settings)
                )
                let gen = UIImpactFeedbackGenerator(style: .medium)
                gen.impactOccurred()
                onDone()
            }
            // Mirror the action's `kcal > 0` guard exactly, so a non-positive value
            // (e.g. a pasted "-50") disables the button instead of a dead no-op tap.
            .disabled((Double(caloriesText) ?? 0) <= 0)
            // Match the app accent — inside this Form the button fell back to the
            // system tint and rendered orange, the only off-brand button in the app.
            .tint(Color.seaGlass)
            .foregroundStyle((Double(caloriesText) ?? 0) <= 0 ? Color.textTertiary : Color.seaGlass)
        }
    }
}

// MARK: - Portion Picker (local FoodItem)

struct PortionPickerView: View {
    let foodItem: FoodItem
    let mealType: MealType
    let date: Date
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
        onDone: @escaping () -> Void
    ) {
        self.foodItem = foodItem
        self.mealType = mealType
        self.date = date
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
            .navigationTitle("Portion wählen")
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
                        FoodLogger.log(
                            foodItem: foodItem,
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
                            date: date,
                            context: modelContext,
                            healthKit: healthKitService,
                            settings: modelContext.ensuredUserSettings(from: settings)
                        )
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
    /// Called after a successful log with the logged kcal (drives the scanner's
    /// multi-scan success toast). Cancelling never invokes this.
    let onDone: (Double) -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var selection: PortionSelection

    init(product: OFFProduct, mealType: MealType, date: Date, viewModel: FoodDatabaseViewModel, onDone: @escaping (Double) -> Void) {
        self.product = product
        self.mealType = mealType
        self.date = date
        self.viewModel = viewModel
        self.onDone = onDone
        // Seed at frame 0 (see PortionPickerView) to avoid the racy "0.125" opening default.
        let src = PortionSource(offProduct: product)
        _selection = State(initialValue: PortionSelection(
            optionIndex: src.defaultServingIndex,
            quantity: src.defaultQuantity
        ))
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
                        if product.proteinPer100g == nil || product.carbsPer100g == nil || product.fatPer100g == nil {
                            Label("Nährwerte unvollständig", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color.warningRed).font(.appCaption)
                        }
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
            .navigationTitle("Portion wählen")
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
                        let item = viewModel.createFoodItem(from: product, context: modelContext)
                        FoodLogger.log(
                            foodItem: item,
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
                            date: date,
                            context: modelContext,
                            healthKit: healthKitService,
                            settings: modelContext.ensuredUserSettings(from: settings)
                        )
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

    var body: some View {
        Button(action: onTap) {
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
                }
                Spacer()
                if isFavorite { Image(systemName: "star.fill").foregroundStyle(Color.seaGlass).font(.appCaption) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.textPrimary)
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
                Text("\(kcal) kcal geloggt")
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
