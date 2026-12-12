import SwiftUI
import SwiftData

/// Create a new Recipe or edit an existing one. The same view handles both modes:
/// pass `recipe: nil` for a new recipe, or pass an existing `Recipe` to edit.
struct RecipeBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    /// nil = creating new; non-nil = editing
    let existingRecipe: Recipe?
    /// Seed list used when launching the builder from a smart-suggestion. Each
    /// FoodItem becomes an ingredient at 1 serving on first appear. Ignored when
    /// editing an existing recipe (we don't want to clobber its ingredients).
    let seedFoodItems: [FoodItem]

    @State private var name: String = ""
    @State private var notes: String = ""
    @State private var servingsYield: Double = 1
    @State private var ingredients: [RecipeIngredient] = []
    @State private var showFoodPicker: Bool = false
    @State private var editingIngredient: RecipeIngredient? = nil
    @State private var initialized: Bool = false
    @State private var persistenceError: String?

    init(recipe: Recipe? = nil, seedFoodItems: [FoodItem] = []) {
        self.existingRecipe = recipe
        self.seedFoodItems = seedFoodItems
    }

    private var totalCalories: Double {
        ingredients.reduce(0) { $0 + $1.calories }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !ingredients.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("z.B. Mein Frühstück", text: $name)
                        .font(.appBody)
                        .foregroundStyle(Color.textPrimary)
                }

                Section("Portionen") {
                    Stepper(value: $servingsYield, in: 1...20, step: 0.5) {
                        HStack {
                            Text("Ergibt")
                                .font(.appBody)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                            Text(String(format: "%.1f Portionen", servingsYield))
                                .font(.appNumericSm)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    Text("z.B. ein Topf Suppe ergibt 4 Portionen — beim Loggen wählst du wieviel du davon gegessen hast.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }

                Section("Zutaten") {
                    if ingredients.isEmpty {
                        Text("Noch keine Zutaten hinzugefügt.")
                            .foregroundStyle(Color.textSecondary)
                            .font(.appBody)
                    } else {
                        ForEach(ingredients, id: \.id) { ing in
                            Button {
                                if ing.foodItem != nil {
                                    editingIngredient = ing
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ing.foodName)
                                            .font(.appBody)
                                            .foregroundStyle(Color.textPrimary)
                                        Text("\(ingredientAmountLabel(for: ing)) · \(Int(ing.calories.rounded())) kcal")
                                            .font(.appCaption)
                                            .foregroundStyle(Color.textSecondary)
                                    }
                                    Spacer()
                                    if ing.foodItem != nil {
                                        Image(systemName: "chevron.right")
                                            .font(.appCaption)
                                            .foregroundStyle(Color.textTertiary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .onDelete(perform: deleteIngredients)
                    }
                    Button(action: { showFoodPicker = true }) {
                        Label("Zutat hinzufügen", systemImage: "plus.circle.fill")
                            .font(.appBody)
                            .foregroundStyle(Color.seaGlass)
                    }
                }

                Section("Notizen (optional)") {
                    TextField("Notizen", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                        .font(.appBody)
                        .foregroundStyle(Color.textPrimary)
                }

                Section {
                    HStack {
                        Text("Gesamt-Kalorien")
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        Spacer()
                        Text("\(Int(totalCalories).formatted()) kcal")
                            .font(.appHeadline)
                            .foregroundStyle(Color.textPrimary)
                            .monospacedDigit()
                    }
                    HStack {
                        Text("Pro Portion")
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                        Spacer()
                        Text("\(Int(totalCalories / max(servingsYield, 0.01)).formatted()) kcal")
                            .font(.appNumericSm)
                            .foregroundStyle(Color.textSecondary)
                            .monospacedDigit()
                    }
                }
            }
            .navigationTitle(existingRecipe == nil ? "Mahlzeit erstellen" : "Mahlzeit bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { save() }
                        .disabled(!canSave)
                        .foregroundStyle(Color.seaGlass)
                }
            }
            .sheet(isPresented: $showFoodPicker) {
                RecipeIngredientPicker { foodItem, servings in
                    addIngredient(foodItem: foodItem, servings: servings)
                }
            }
            .sheet(item: $editingIngredient) { ing in
                if let item = ing.foodItem {
                    RecipeIngredientPortionSheet(
                        item: item,
                        initialDefaultServings: ing.servings,
                        buttonTitle: "Menge aktualisieren"
                    ) { newServings in
                        updateIngredient(ing, servings: newServings)
                    }
                }
            }
            .alert("Mahlzeit konnte nicht gespeichert werden", isPresented: Binding(
                get: { persistenceError != nil },
                set: { if !$0 { persistenceError = nil } }
            )) {
                Button("OK", role: .cancel) { persistenceError = nil }
            } message: {
                Text(persistenceError ?? "Bitte versuche es erneut.")
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                if let r = existingRecipe {
                    name = r.name
                    notes = r.notes ?? ""
                    servingsYield = r.servingsYield
                    ingredients = r.ingredients
                } else if !seedFoodItems.isEmpty {
                    // Smart-suggest path: pre-populate using the user's most recently
                    // logged portion for each food (or a realistic 100g / 1-unit default),
                    // never a 1-gram stub for g/ml-default foods.
                    for item in seedFoodItems {
                        let initialServings = defaultSeedServings(for: item)
                        addIngredient(foodItem: item, servings: initialServings)
                    }
                }
            }
        }
    }

    private func defaultSeedServings(for item: FoodItem) -> Double {
        let defaultGrams = max(item.defaultServing.gramEquivalent, 1e-9)
        if let recent = FoodLogger.mostRecentEntry(for: item, in: modelContext) {
            let source = PortionSource(foodItem: item)
            let sel = source.selection(forLastServings: recent.servings, label: recent.servingLabel)
            let totalGrams = sel.quantity * source.option(at: sel.optionIndex).gramEquivalent
            let inDefaultUnits = totalGrams / defaultGrams
            if inDefaultUnits.isFinite && inDefaultUnits > 0 {
                return inDefaultUnits
            }
        }
        return item.defaultServing.isBaseUnit ? 100.0 : 1.0
    }

    private func ingredientAmountLabel(for ing: RecipeIngredient) -> String {
        let qty = PortionSource.formatQuantity(ing.servings)
        if let unit = ing.foodItem?.servingUnit {
            return "\(qty) \(unit)"
        }
        return "\(qty) Portion\(ing.servings == 1.0 ? "" : "en")"
    }

    private func updateIngredient(_ ing: RecipeIngredient, servings: Double) {
        guard let item = ing.foodItem else { return }
        let m = item.micros(grams: item.servingSize * servings)
        ing.servings = servings
        ing.calories = item.caloriesPerServing * servings
        ing.protein = item.proteinPerServing.map { $0 * servings }
        ing.carbs = item.carbsPerServing.map { $0 * servings }
        ing.fat = item.fatPerServing.map { $0 * servings }
        ing.sugar = m.sugar
        ing.fiber = m.fiber
        ing.salt = m.salt
    }

    private func addIngredient(foodItem: FoodItem, servings: Double) {
        let m = foodItem.micros(grams: foodItem.servingSize * servings)
        let newIng = RecipeIngredient(
            foodItem: foodItem,
            foodName: foodItem.name,
            servings: servings,
            calories: foodItem.caloriesPerServing * servings,
            protein: foodItem.proteinPerServing.map { $0 * servings },
            carbs: foodItem.carbsPerServing.map { $0 * servings },
            fat: foodItem.fatPerServing.map { $0 * servings },
            sugar: m.sugar,
            fiber: m.fiber,
            salt: m.salt
        )
        ingredients.append(newIng)
    }

    private func deleteIngredients(at offsets: IndexSet) {
        ingredients.remove(atOffsets: offsets)
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespaces)

        if let r = existingRecipe {
            // Edit: replace the ingredient set. `ingredients` may still reference
            // the recipe's *original* RecipeIngredient objects (seeded in onAppear
            // via `ingredients = r.ingredients`). Deleting those and then
            // re-inserting the same instances is undefined in SwiftData — a
            // deleted object must not be re-inserted. So snapshot the edited list
            // into fresh RecipeIngredient instances and swap the relationship.
            for old in r.ingredients {
                modelContext.delete(old)
            }
            let fresh = ingredients.map { src in
                RecipeIngredient(
                    foodItem: src.foodItem,
                    foodName: src.foodName,
                    servings: src.servings,
                    calories: src.calories,
                    protein: src.protein,
                    carbs: src.carbs,
                    fat: src.fat,
                    sugar: src.effectiveSugar,
                    fiber: src.effectiveFiber,
                    salt: src.effectiveSalt
                )
            }
            r.name = trimmedName
            r.notes = trimmedNotes.isEmpty ? nil : trimmedNotes
            r.servingsYield = servingsYield
            for ing in fresh {
                ing.recipe = r
                modelContext.insert(ing)
            }
            r.ingredients = fresh
            r.recomputeTotals()
        } else {
            // Create new
            let r = Recipe(
                name: trimmedName,
                notes: trimmedNotes.isEmpty ? nil : trimmedNotes,
                servingsYield: servingsYield
            )
            modelContext.insert(r)
            for ing in ingredients {
                ing.recipe = r
                modelContext.insert(ing)
            }
            r.ingredients = ingredients
            r.recomputeTotals()
        }

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            persistenceError = error.localizedDescription
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismiss()
    }
}

/// Modal that lets user pick a FoodItem and specify an exact portion (using
/// `PortionPickerCard`, supporting full g/ml amounts and named servings without
/// a 20 g stepper cap).
struct RecipeIngredientPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FoodItem.updatedAt, order: .reverse) private var allFoodItems: [FoodItem]
    @State private var searchText: String = ""
    @State private var selectedFoodItem: FoodItem? = nil

    let onAdd: (FoodItem, Double) -> Void

    private var filtered: [FoodItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return allFoodItems }
        return allFoodItems.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private func subtitle(for item: FoodItem) -> String {
        if item.defaultServing.isBaseUnit {
            return "\(Int(item.caloriesPer100.rounded()).formatted()) kcal / 100 \(item.baseUnit)"
        }
        return "\(Int(item.caloriesPerServing.rounded()).formatted()) kcal / \(item.servingUnit)"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let item = selectedFoodItem {
                    RecipeIngredientPortionEditor(
                        item: item,
                        initialDefaultServings: nil,
                        buttonTitle: "Zur Zutaten-Liste hinzufügen",
                        onConfirm: { defaultServings in
                            onAdd(item, defaultServings)
                            dismiss()
                        },
                        onChangeFood: {
                            selectedFoodItem = nil
                        }
                    )
                } else {
                    VStack(spacing: 0) {
                        SearchField(text: $searchText, placeholder: "Lebensmittel suchen")
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .padding(.bottom, 8)

                        List {
                            ForEach(filtered) { item in
                                Button(action: { selectedFoodItem = item }) {
                                    HStack(spacing: 12) {
                                        FoodThumbnail(foodName: item.name, mealContext: nil, size: 44)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name)
                                                .font(.appBody)
                                                .foregroundStyle(Color.textPrimary)
                                            Text(subtitle(for: item))
                                                .font(.appCaption)
                                                .foregroundStyle(Color.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.appCaption)
                                            .foregroundStyle(Color.textTertiary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(selectedFoodItem == nil ? "Zutat wählen" : "Menge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
    }
}

private struct RecipeIngredientPortionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: FoodItem
    let initialDefaultServings: Double
    let buttonTitle: String
    let onConfirm: (Double) -> Void

    var body: some View {
        NavigationStack {
            RecipeIngredientPortionEditor(
                item: item,
                initialDefaultServings: initialDefaultServings,
                buttonTitle: buttonTitle,
                onConfirm: { servings in
                    onConfirm(servings)
                    dismiss()
                },
                onChangeFood: nil
            )
            .navigationTitle("Menge bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
    }
}

private struct RecipeIngredientPortionEditor: View {
    let item: FoodItem
    let buttonTitle: String
    let onConfirm: (Double) -> Void
    let onChangeFood: (() -> Void)?

    private let source: PortionSource
    @State private var selection: PortionSelection

    init(
        item: FoodItem,
        initialDefaultServings: Double?,
        buttonTitle: String,
        onConfirm: @escaping (Double) -> Void,
        onChangeFood: (() -> Void)?
    ) {
        self.item = item
        self.buttonTitle = buttonTitle
        self.onConfirm = onConfirm
        self.onChangeFood = onChangeFood
        let src = PortionSource(foodItem: item)
        self.source = src
        if let initial = initialDefaultServings, initial > 0 {
            let idx = min(max(src.defaultServingIndex, 0), max(src.servingOptions.count - 1, 0))
            _selection = State(initialValue: PortionSelection(optionIndex: idx, quantity: initial))
        } else {
            _selection = State(initialValue: PortionSelection(
                optionIndex: src.defaultServingIndex,
                quantity: src.defaultQuantity
            ))
        }
    }

    /// Converts the chosen unit + quantity back into multiples of `item.defaultServing`
    /// so `RecipeIngredient.servings * item.caloriesPerServing` stays exact with no schema change.
    private var defaultServingMultiple: Double {
        let chosenGrams = selection.quantity * source.option(at: selection.optionIndex).gramEquivalent
        let baseGrams = max(item.defaultServing.gramEquivalent, 1e-9)
        return chosenGrams / baseGrams
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text(item.name)
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)

                PortionPickerCard(source: source, selection: $selection)

                Button {
                    guard defaultServingMultiple > 0 else { return }
                    onConfirm(defaultServingMultiple)
                } label: {
                    Text(buttonTitle)
                        .primaryCTAStyle()
                }
                .buttonStyle(.plain)
                .disabled(defaultServingMultiple <= 0)

                if let onChangeFood {
                    Button("Anderes auswählen", action: onChangeFood)
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .padding(20)
        }
        .background(Color.bgPrimary)
    }
}
