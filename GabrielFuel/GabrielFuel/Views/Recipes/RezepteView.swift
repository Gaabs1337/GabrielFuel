import SwiftUI
import SwiftData

/// Top-level Rezepte tab. Promoted from the second segment of the old
/// food-database tab (dropped in Stage 10A). Acts as a hero-header wrapper around
/// the existing `RecipeListView`, which still ships the "+" toolbar item, the
/// recipe-builder sheet, and swipe actions.
struct RezepteView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 4) {
                    Text("MAHLZEITEN")
                        .font(.appPill).tracking(1.5)
                        .foregroundStyle(Color.seaGlass)
                    Text("Rezepte")
                        .font(.appHero)
                        .foregroundStyle(Color.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)

                // No logContext = tapping a recipe opens the edit view (browse mode).
                RecipeListView()
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

#Preview {
    RezepteView()
        .modelContainer(for: [Recipe.self, FoodItem.self, LogEntry.self], inMemory: true)
}
