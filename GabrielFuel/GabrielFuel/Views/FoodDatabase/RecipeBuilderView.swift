import SwiftUI
import SwiftData

/// Create a new Recipe or edit an existing one. The same view handles both modes:
/// pass `recipe: nil` for a new recipe, or pass an existing `Recipe` to edit.
struct RecipeBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var allFoodItems: [FoodItem]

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
    @State private var pendingFoodItem: FoodItem? = nil
    @State private var pendingServings: Double = 1.0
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
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ing.foodName)
                                        .font(.appBody)
                                        .foregroundStyle(Color.textPrimary)
                                    Text(String(format: "%.1f Portion%@ · %d kcal",
                                                ing.servings,
                                                ing.servings == 1.0 ? "" : "en",
                                                Int(ing.calories)))
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textSecondary)
                                }
                                Spacer()
                            }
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
                    // Smart-suggest path: pre-populate one ingredient per seed
                    // FoodItem at 1 serving. The user can adjust portions or
                    // remove ingredients before saving. Name stays empty so they
                    // have to title it consciously — auto-naming "Frühstück 17.5."
                    // would just rot.
                    for item in seedFoodItems {
                        addIngredient(foodItem: item, servings: 1.0)
                    }
                }
            }
        }
    }

    private func addIngredient(foodItem: FoodItem, servings: Double) {
        let newIng = RecipeIngredient(
            foodItem: foodItem,
            foodName: foodItem.name,
            servings: servings,
            calories: foodItem.caloriesPerServing * servings,
            protein: foodItem.proteinPerServing.map { $0 * servings },
            carbs: foodItem.carbsPerServing.map { $0 * servings },
            fat: foodItem.fatPerServing.map { $0 * servings }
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
                    fat: src.fat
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

/// Modal that lets user pick a FoodItem and specify servings to add as a recipe ingredient.
struct RecipeIngredientPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FoodItem.updatedAt, order: .reverse) private var allFoodItems: [FoodItem]
    @State private var searchText: String = ""
    @State private var selectedFoodItem: FoodItem? = nil
    @State private var servings: Double = 1.0

    let onAdd: (FoodItem, Double) -> Void

    private var filtered: [FoodItem] {
        if searchText.isEmpty { return allFoodItems }
        return allFoodItems.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let item = selectedFoodItem {
                    Form {
                        Section("Ausgewählt") {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name)
                                    .font(.appHeadline)
                                    .foregroundStyle(Color.textPrimary)
                                Text("\(Int(item.caloriesPerServing).formatted()) kcal / \(item.servingUnit)")
                                    .font(.appCaption)
                                    .foregroundStyle(Color.textSecondary)
                            }
                        }
                        Section("Portionen") {
                            Stepper(value: $servings, in: 0.1...20, step: 0.1) {
                                Text(String(format: "%.1f Portionen", servings))
                                    .font(.appNumericSm)
                                    .foregroundStyle(Color.textPrimary)
                            }
                            HStack {
                                Text("Kalorien")
                                    .font(.appBody)
                                    .foregroundStyle(Color.textPrimary)
                                Spacer()
                                Text("\(Int(item.caloriesPerServing * servings).formatted()) kcal")
                                    .font(.appNumericSm)
                                    .foregroundStyle(Color.textSecondary)
                                    .monospacedDigit()
                            }
                        }
                        Section {
                            Button(action: {
                                onAdd(item, servings)
                                dismiss()
                            }) {
                                Text("Zur Zutaten-Liste hinzufügen")
                                    .font(.appHeadline)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.seaGlass)

                            Button("Anderes auswählen") {
                                selectedFoodItem = nil
                                servings = 1.0
                            }
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                            .frame(maxWidth: .infinity)
                        }
                    }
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
                                            Text("\(Int(item.caloriesPerServing).formatted()) kcal / \(item.servingUnit)")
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
