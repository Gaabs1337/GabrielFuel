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

    @State private var name: String = ""
    @State private var notes: String = ""
    @State private var servingsYield: Double = 1
    @State private var ingredients: [RecipeIngredient] = []
    @State private var showFoodPicker: Bool = false
    @State private var pendingFoodItem: FoodItem? = nil
    @State private var pendingServings: Double = 1.0
    @State private var initialized: Bool = false

    init(recipe: Recipe? = nil) {
        self.existingRecipe = recipe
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
                }

                Section("Portionen") {
                    Stepper(value: $servingsYield, in: 1...20, step: 0.5) {
                        HStack {
                            Text("Ergibt")
                            Spacer()
                            Text(String(format: "%.1f Portionen", servingsYield))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("z.B. ein Topf Suppe ergibt 4 Portionen — beim Loggen wählst du wieviel du davon gegessen hast.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Section("Zutaten") {
                    if ingredients.isEmpty {
                        Text("Noch keine Zutaten hinzugefügt.")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    } else {
                        ForEach(ingredients, id: \.id) { ing in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ing.foodName).font(.subheadline.weight(.medium))
                                    Text(String(format: "%.1f Portion%@ · %d kcal",
                                                ing.servings,
                                                ing.servings == 1.0 ? "" : "en",
                                                Int(ing.calories)))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .onDelete(perform: deleteIngredients)
                    }
                    Button(action: { showFoodPicker = true }) {
                        Label("Zutat hinzufügen", systemImage: "plus.circle.fill")
                    }
                }

                Section("Notizen (optional)") {
                    TextField("Notizen", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section {
                    HStack {
                        Text("Gesamt-Kalorien")
                        Spacer()
                        Text("\(Int(totalCalories)) kcal")
                            .font(.headline)
                            .monospacedDigit()
                    }
                    HStack {
                        Text("Pro Portion")
                        Spacer()
                        Text("\(Int(totalCalories / max(servingsYield, 0.01))) kcal")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .navigationTitle(existingRecipe == nil ? "Rezept erstellen" : "Rezept bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { save() }
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showFoodPicker) {
                RecipeIngredientPicker { foodItem, servings in
                    addIngredient(foodItem: foodItem, servings: servings)
                }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                if let r = existingRecipe {
                    name = r.name
                    notes = r.notes ?? ""
                    servingsYield = r.servingsYield
                    ingredients = r.ingredients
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
            // Edit: clear old ingredients, replace with new
            for old in r.ingredients {
                modelContext.delete(old)
            }
            r.name = trimmedName
            r.notes = trimmedNotes.isEmpty ? nil : trimmedNotes
            r.servingsYield = servingsYield
            for ing in ingredients {
                ing.recipe = r
                modelContext.insert(ing)
            }
            r.ingredients = ingredients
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
                                Text(item.name).font(.headline)
                                Text("\(Int(item.caloriesPerServing)) kcal / Portion")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Section("Portionen") {
                            Stepper(value: $servings, in: 0.1...20, step: 0.1) {
                                Text(String(format: "%.1f Portionen", servings))
                                    .monospacedDigit()
                            }
                            HStack {
                                Text("Kalorien")
                                Spacer()
                                Text("\(Int(item.caloriesPerServing * servings)) kcal")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        Section {
                            Button(action: {
                                onAdd(item, servings)
                                dismiss()
                            }) {
                                Text("Zur Zutaten-Liste hinzufügen")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Anderes auswählen") {
                                selectedFoodItem = nil
                                servings = 1.0
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    List {
                        ForEach(filtered) { item in
                            Button(action: { selectedFoodItem = item }) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                        Text("\(Int(item.caloriesPerServing)) kcal / Portion")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                    .searchable(text: $searchText, prompt: "Lebensmittel suchen")
                }
            }
            .navigationTitle(selectedFoodItem == nil ? "Zutat wählen" : "Menge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
    }
}
