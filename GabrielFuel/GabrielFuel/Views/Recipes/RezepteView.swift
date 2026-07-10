import SwiftUI
import SwiftData

/// Top-level Rezepte tab. Promoted from the second segment of the old
/// food-database tab (dropped in Stage 10A). Acts as a hero-header wrapper around
/// the existing `RecipeListView`, which still ships the "+" toolbar item, the
/// recipe-builder sheet, and swipe actions.
///
/// Phase 3C added a smart-suggestions block at the top: when the user has eaten
/// the same combo of foods on 3+ distinct days in the past 14, we surface a
/// card with a "Speichern" CTA that opens RecipeBuilder pre-filled.
struct RezepteView: View {
    @Query private var entries: [LogEntry]
    @Query private var recipes: [Recipe]
    @Query private var foodItems: [FoodItem]
    @State private var seedFoodItems: [FoodItem] = []
    @State private var showBuilderFromSuggestion = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    VStack(spacing: 4) {
                        Text("GESPEICHERT")
                            .font(.appPill).tracking(1.5)
                            .foregroundStyle(Color.seaGlass)
                        Text("Mahlzeiten")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)

                    RecipeSuggestionsList(
                        entries: entries,
                        existingRecipes: recipes,
                        allFoodItems: foodItems
                    ) { foods in
                        seedFoodItems = foods
                        showBuilderFromSuggestion = true
                    }

                    // No logContext = tapping a recipe opens the edit view (browse mode).
                    RecipeListView(emptyStateStyle: .compact)
                        .frame(minHeight: recipes.isEmpty ? 96 : 400)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showBuilderFromSuggestion) {
                RecipeBuilderView(seedFoodItems: seedFoodItems)
            }
        }
    }
}

#Preview {
    RezepteView()
        .modelContainer(for: [Recipe.self, FoodItem.self, LogEntry.self], inMemory: true)
}
