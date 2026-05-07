import Foundation
import SwiftData

/// A saved combination of foods that can be logged with one tap. Each Recipe owns a list
/// of RecipeIngredient (cascade delete). Totals are stored to avoid recomputation on every
/// log. When the user edits ingredients, totals are recomputed.
@Model
class Recipe {
    var id: UUID
    var name: String
    /// Optional notes (e.g. "mein Frühstück nach dem Workout").
    var notes: String?
    /// Number of servings the recipe yields. E.g. cake = 8 slices, soup pot = 4 portions.
    /// When logging, kcal is divided by this and multiplied by user's portion factor.
    var servingsYield: Double
    var isFavorite: Bool

    // Stored totals (computed from ingredients on save)
    var totalCalories: Double
    var totalProtein: Double?
    var totalCarbs: Double?
    var totalFat: Double?

    @Relationship(deleteRule: .cascade, inverse: \RecipeIngredient.recipe)
    var ingredients: [RecipeIngredient] = []

    var createdAt: Date
    var lastUsedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        notes: String? = nil,
        servingsYield: Double = 1,
        isFavorite: Bool = false,
        totalCalories: Double = 0,
        totalProtein: Double? = nil,
        totalCarbs: Double? = nil,
        totalFat: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.servingsYield = servingsYield
        self.isFavorite = isFavorite
        self.totalCalories = totalCalories
        self.totalProtein = totalProtein
        self.totalCarbs = totalCarbs
        self.totalFat = totalFat
        self.createdAt = Date()
    }

    /// Recomputes stored totals from current ingredients. Call after editing ingredients.
    func recomputeTotals() {
        totalCalories = ingredients.reduce(0) { $0 + $1.calories }
        let p = ingredients.compactMap { $0.protein }.reduce(0, +)
        let c = ingredients.compactMap { $0.carbs }.reduce(0, +)
        let f = ingredients.compactMap { $0.fat }.reduce(0, +)
        totalProtein = ingredients.contains(where: { $0.protein != nil }) ? p : nil
        totalCarbs = ingredients.contains(where: { $0.carbs != nil }) ? c : nil
        totalFat = ingredients.contains(where: { $0.fat != nil }) ? f : nil
    }

    /// Per-serving calories — what a single "1.0 portion" of the recipe contributes.
    var caloriesPerServing: Double { totalCalories / max(servingsYield, 0.01) }
    var proteinPerServing: Double? { totalProtein.map { $0 / max(servingsYield, 0.01) } }
    var carbsPerServing: Double? { totalCarbs.map { $0 / max(servingsYield, 0.01) } }
    var fatPerServing: Double? { totalFat.map { $0 / max(servingsYield, 0.01) } }
}

/// One ingredient within a Recipe. Snapshot of FoodItem nutrition at the time of adding —
/// avoids stale-link issues if FoodItem is later edited or deleted.
@Model
class RecipeIngredient {
    var id: UUID
    var recipe: Recipe?
    /// Weak ref — may go nil if FoodItem is deleted. We always have foodName + macros locally.
    var foodItem: FoodItem?
    /// Snapshot of food's name at add-time.
    var foodName: String
    /// How many servings of `foodItem` this ingredient contributes (e.g. 0.5 servings).
    var servings: Double
    /// Snapshot of computed values at add-time.
    var calories: Double
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        foodItem: FoodItem? = nil,
        foodName: String,
        servings: Double = 1.0,
        calories: Double,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil
    ) {
        self.id = id
        self.foodItem = foodItem
        self.foodName = foodName
        self.servings = servings
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.createdAt = Date()
    }
}
