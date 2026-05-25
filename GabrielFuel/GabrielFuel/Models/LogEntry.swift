import Foundation
import SwiftData

/// The four fixed meal slots shown on the home screen.
enum MealType: String, Codable, CaseIterable {
    case breakfast = "Frühstück"
    case lunch = "Mittagessen"
    case dinner = "Abendessen"
    case snack = "Snacks"

    var icon: String {
        switch self {
        case .breakfast: return "sunrise.fill"
        case .lunch: return "sun.max.fill"
        case .dinner: return "moon.fill"
        case .snack: return "apple.logo"
        }
    }
}

/// A single food log entry tied to a meal slot and a calendar day.
/// `foodName` is always a snapshot copy of the product name so deleting the `FoodItem`
/// does not corrupt historical data. `date` is always normalised to start-of-day.
@Model
class LogEntry {
    var id: UUID
    /// Weak reference — may be nil if the food item was deleted (Quick-Add entries start nil).
    var foodItem: FoodItem?
    /// Snapshot of the product name at log time, used for display even if foodItem is deleted.
    var foodName: String
    var servings: Double
    /// Pre-computed kcal total (caloriesPerServing × servings) stored for fast aggregation.
    var calories: Double
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var mealType: MealType
    /// Unit name chosen at log time ("Stück", "Portion", "g"). nil ⇒ legacy/"Portion".
    var servingLabel: String?
    /// Normalised to Calendar.startOfDay for straightforward date-range queries.
    var date: Date
    var createdAt: Date

    init(
        id: UUID = UUID(),
        foodItem: FoodItem? = nil,
        foodName: String,
        servings: Double = 1.0,
        servingLabel: String? = nil,
        calories: Double,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil,
        mealType: MealType,
        date: Date = Date()
    ) {
        self.id = id
        self.foodItem = foodItem
        self.foodName = foodName
        self.servings = servings
        self.servingLabel = servingLabel
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.mealType = mealType
        self.date = Calendar.current.startOfDay(for: date)
        self.createdAt = Date()
    }
}
