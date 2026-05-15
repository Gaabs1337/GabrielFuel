import SwiftUI
import SwiftData

enum AddFoodTab: String, CaseIterable {
    case search = "Suche"
    case barcode = "Barcode"
    case quickAdd = "Quick-Add"
    case recipe = "Rezept"
}

struct AddFoodSheet: View {
    let mealType: MealType
    let date: Date
    let initialTab: AddFoodTab
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allFoodItems: [FoodItem]
    @State private var viewModel = FoodDatabaseViewModel()
    @State private var activeTab: AddFoodTab
    @State private var showNewFoodItem = false
    @State private var newFoodInitialName = ""
    @State private var selectedProduct: OFFProduct?
    @State private var selectedFoodItem: FoodItem?
    @State private var showPortionPicker = false
    @State private var showScanNotFound = false
    @EnvironmentObject private var networkMonitor: NetworkMonitor

    init(mealType: MealType, date: Date, initialTab: AddFoodTab = .search) {
        self.mealType = mealType
        self.date = date
        self.initialTab = initialTab
        self._activeTab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Eingabemethode", selection: $activeTab) {
                    ForEach(AddFoodTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                switch activeTab {
                case .search:
                    SearchFoodView(
                        viewModel: viewModel,
                        allFoodItems: allFoodItems,
                        isConnected: networkMonitor.isConnected,
                        onSelectFoodItem: { item in
                            selectedFoodItem = item
                            showPortionPicker = true
                        },
                        onSelectOFFProduct: { product in
                            selectedProduct = product
                            showPortionPicker = true
                        },
                        onCreateNew: {
                            newFoodInitialName = viewModel.searchText
                            showNewFoodItem = true
                        }
                    )
                case .barcode:
                    BarcodeScannerView { barcode in
                        Task {
                            do {
                                let product = try await viewModel.lookupBarcode(barcode)
                                await MainActor.run {
                                    selectedProduct = product
                                    showPortionPicker = true
                                }
                            } catch {
                                await MainActor.run { showScanNotFound = true }
                            }
                        }
                    }
                    .sheet(isPresented: $showScanNotFound) {
                        ConfirmSheet(
                            title: "Produkt nicht gefunden",
                            message: "Dieser Barcode ist nicht in der Datenbank. Möchtest du das Lebensmittel manuell anlegen?",
                            actions: [
                                .init(label: "Manuell anlegen", role: .primary) {
                                    newFoodInitialName = ""
                                    showNewFoodItem = true
                                },
                                .init(label: "Abbrechen", role: .neutral) {}
                            ]
                        )
                    }
                case .quickAdd:
                    QuickAddView(mealType: mealType, date: date) {
                        dismiss()
                    }
                case .recipe:
                    RecipeListView(logContext: (mealType, date), onLogged: {
                        dismiss()
                    })
                }
            }
            .navigationTitle("Lebensmittel hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .sheet(isPresented: $showNewFoodItem) {
                NewFoodItemView(initialName: newFoodInitialName) { item in
                    selectedFoodItem = item
                    showPortionPicker = true
                }
            }
            .sheet(isPresented: $showPortionPicker) {
                if let item = selectedFoodItem {
                    PortionPickerView(foodItem: item, mealType: mealType, date: date) {
                        dismiss()
                    }
                } else if let product = selectedProduct {
                    OFFPortionPickerView(
                        product: product,
                        mealType: mealType,
                        date: date,
                        viewModel: viewModel
                    ) {
                        dismiss()
                    }
                }
            }
            .onChange(of: networkMonitor.isConnected) {
                viewModel.triggerOFFSearch(isConnected: networkMonitor.isConnected)
            }
        }
    }
}

// MARK: - Search

struct SearchFoodView: View {
    @Bindable var viewModel: FoodDatabaseViewModel
    let allFoodItems: [FoodItem]
    let isConnected: Bool
    let onSelectFoodItem: (FoodItem) -> Void
    let onSelectOFFProduct: (OFFProduct) -> Void
    let onCreateNew: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SearchField(text: $viewModel.searchText, placeholder: "Lebensmittel suchen…")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

            List {
                if !isConnected {
                    Label("Offline – nur gespeicherte Lebensmittel", systemImage: "wifi.slash")
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                        .listRowBackground(Color.seaGlassDim)
                }

                Section("Zuletzt verwendet") {
                    ForEach(viewModel.recentItems(from: allFoodItems)) { item in
                        FoodItemRow(item: item) { onSelectFoodItem(item) }
                    }
                }

                if viewModel.searchText.isEmpty {
                    Section("Favoriten") {
                        ForEach(viewModel.favorites(from: allFoodItems)) { item in
                            FoodItemRow(item: item) { onSelectFoodItem(item) }
                        }
                    }
                } else {
                    let localResults = viewModel.search(localItems: allFoodItems, isConnected: isConnected)
                    if !localResults.isEmpty {
                        Section("Lokal") {
                            ForEach(localResults) { item in
                                FoodItemRow(item: item) { onSelectFoodItem(item) }
                            }
                        }
                    }

                    if isConnected {
                        Section("OpenFoodFacts") {
                            if viewModel.isSearchingOFF {
                                ProgressView().frame(maxWidth: .infinity)
                            } else if let err = viewModel.offError {
                                Text(err).foregroundStyle(Color.warningRed).font(.appCaption)
                            } else {
                                ForEach(viewModel.offResults, id: \.offId) { product in
                                    OFFProductRow(product: product) { onSelectOFFProduct(product) }
                                }
                            }
                        }
                    }

                    Section {
                        Button(action: onCreateNew) {
                            Label("Neu anlegen: \"\(viewModel.searchText)\"", systemImage: "plus.circle")
                        }
                    }
                }
            }
        }
        .onChange(of: viewModel.searchText) {
            viewModel.triggerOFFSearch(isConnected: isConnected)
        }
    }
}

struct FoodItemRow: View {
    let item: FoodItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.appBody)
                    Text("\(Int(item.caloriesPerServing)) kcal · \(Int(item.servingSize))\(item.servingUnit)")
                        .font(.appCaption).foregroundStyle(Color.textSecondary)
                }
                Spacer()
                if item.isFavorite {
                    Image(systemName: "star.fill").foregroundStyle(Color.seaGlass).font(.appCaption)
                }
            }
        }
        .foregroundStyle(Color.textPrimary)
    }
}

struct OFFProductRow: View {
    let product: OFFProduct
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name).font(.appBody)
                Text("\(Int(product.caloriesPer100g)) kcal / 100g")
                    .font(.appCaption).foregroundStyle(Color.textSecondary)
            }
        }
        .foregroundStyle(Color.textPrimary)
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

    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    var body: some View {
        Form {
            Section("Name (optional)") {
                TextField("Beschreibung", text: $name)
            }
            Section("Kalorien") {
                TextField("0", text: $caloriesText)
                    .keyboardType(.numberPad)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("kcal").font(.appHeadline).foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity)
            }
            Button("Hinzufügen") {
                guard let kcal = Double(caloriesText), kcal > 0 else { return }
                let entry = LogEntry(
                    foodName: name,
                    calories: kcal,
                    mealType: mealType,
                    date: date
                )
                modelContext.insert(entry)
                if syncEnabled {
                    let entryId = entry.id
                    Task {
                        try? await healthKitService.writeCalories(kcal, date: date, externalId: entryId)
                        await MainActor.run { settings.first?.healthKitLastSync = Date() }
                    }
                }
                let gen = UIImpactFeedbackGenerator(style: .medium)
                gen.impactOccurred()
                onDone()
            }
            .disabled(Double(caloriesText) == nil || Double(caloriesText) == 0)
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
    @State private var servingsText: String = "1"

    private var servings: Double { Double(servingsText) ?? 0 }
    private var isValidServings: Bool { servings > 0 }
    private var kcal: Double { NutritionCalculator.calories(for: foodItem, servings: servings) }
    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section("Lebensmittel") {
                    Text(foodItem.name).font(.appHeadline)
                    Text("\(Int(foodItem.caloriesPerServing)) kcal · \(Int(foodItem.servingSize))\(foodItem.servingUnit)")
                        .foregroundStyle(Color.textSecondary)
                }
                Section("Portionen") {
                    TextField("1", text: $servingsText).keyboardType(.decimalPad)
                }
                Section("Gesamt") {
                    Text("\(Int(kcal)) kcal").font(.appHeadline)
                }
            }
            .navigationTitle("Portion wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") {
                        guard isValidServings else { return }
                        let protein = NutritionCalculator.protein(for: foodItem, servings: servings)
                        let carbs   = NutritionCalculator.carbs(for: foodItem, servings: servings)
                        let fat     = NutritionCalculator.fat(for: foodItem, servings: servings)
                        let entry = LogEntry(
                            foodItem: foodItem,
                            foodName: foodItem.name,
                            servings: servings,
                            calories: kcal,
                            protein: protein,
                            carbs: carbs,
                            fat: fat,
                            mealType: mealType,
                            date: date
                        )
                        foodItem.updatedAt = Date()
                        modelContext.insert(entry)
                        if syncEnabled {
                            let entryId = entry.id
                            Task {
                                try? await healthKitService.writeCalories(kcal, date: date, externalId: entryId)
                                try? await healthKitService.writeMacros(protein: protein, carbs: carbs, fat: fat, date: date, externalId: entryId)
                                await MainActor.run { settings.first?.healthKitLastSync = Date() }
                            }
                        }
                        let gen = UIImpactFeedbackGenerator(style: .medium)
                        gen.impactOccurred()
                        dismiss()
                        onDone()
                    }
                    .disabled(!isValidServings)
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
    let onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var servingsText: String = "1"

    private var servings: Double { Double(servingsText) ?? 0 }
    private var isValidServings: Bool { servings > 0 }
    private var syncEnabled: Bool { settings.first?.healthKitSyncEnabled ?? false }

    /// Weight of one serving in grams (parsed from OFF serving_size string, defaults to 100g).
    private var servingGrams: Double {
        guard let sizeStr = product.servingSize,
              let num = Double(sizeStr.filter { $0.isNumber || $0 == "." }),
              num > 0 else { return 100 }
        return num
    }

    private var kcal: Double { (product.caloriesPer100g / 100) * servingGrams * servings }

    private func macroGrams(_ per100g: Double?) -> Double? {
        per100g.map { ($0 / 100) * servingGrams * servings }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Produkt") {
                    Text(product.name).font(.appHeadline)
                    if product.proteinPer100g == nil || product.carbsPer100g == nil || product.fatPer100g == nil {
                        Label("Nährwerte unvollständig", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.warningRed).font(.appCaption)
                    }
                }
                Section("Menge (in Einheiten à \(product.servingSize ?? "100g"))") {
                    TextField("1", text: $servingsText).keyboardType(.decimalPad)
                }
                Section("Gesamt") {
                    Text("\(Int(kcal)) kcal").font(.appHeadline)
                }
            }
            .navigationTitle("Portion wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") {
                        guard isValidServings else { return }
                        let protein = macroGrams(product.proteinPer100g)
                        let carbs   = macroGrams(product.carbsPer100g)
                        let fat     = macroGrams(product.fatPer100g)
                        let item = viewModel.createFoodItem(from: product, context: modelContext)
                        let entry = LogEntry(
                            foodItem: item,
                            foodName: product.name,
                            servings: servings,
                            calories: kcal,
                            protein: protein,
                            carbs: carbs,
                            fat: fat,
                            mealType: mealType,
                            date: date
                        )
                        modelContext.insert(entry)
                        if syncEnabled {
                            let entryId = entry.id
                            Task {
                                try? await healthKitService.writeCalories(kcal, date: date, externalId: entryId)
                                try? await healthKitService.writeMacros(protein: protein, carbs: carbs, fat: fat, date: date, externalId: entryId)
                                await MainActor.run { settings.first?.healthKitLastSync = Date() }
                            }
                        }
                        let gen = UIImpactFeedbackGenerator(style: .medium)
                        gen.impactOccurred()
                        dismiss()
                        onDone()
                    }
                    .disabled(!isValidServings)
                }
            }
        }
    }
}
