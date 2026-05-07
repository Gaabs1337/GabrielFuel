import SwiftUI
import SwiftData

/// Browse all saved recipes. Tap to log, swipe to favorite or delete, "+" to create new.
/// Used as a section in FoodDatabaseView and as the content of the "Rezept" tab in AddFoodSheet.
struct RecipeListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Recipe.lastUsedAt, order: .reverse)
    private var rawRecipes: [Recipe]
    /// Favorites first, then by lastUsedAt desc. We sort in-memory because SwiftData @Query
    /// SortDescriptors don't support Bool keypaths directly.
    private var recipes: [Recipe] {
        rawRecipes.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite && !rhs.isFavorite }
            return (lhs.lastUsedAt ?? .distantPast) > (rhs.lastUsedAt ?? .distantPast)
        }
    }
    @State private var showBuilder = false
    @State private var editingRecipe: Recipe? = nil

    /// If set, tapping a recipe presents the log sheet for this meal/date.
    /// If nil, tapping opens the edit view.
    let logContext: (mealType: MealType, date: Date)?
    /// Called after a recipe is logged, so caller can dismiss its containing sheet.
    let onLogged: (() -> Void)?

    init(logContext: (MealType, Date)? = nil, onLogged: (() -> Void)? = nil) {
        self.logContext = logContext
        self.onLogged = onLogged
    }

    @State private var loggingRecipe: Recipe? = nil

    var body: some View {
        VStack(spacing: 0) {
            if recipes.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(recipes) { recipe in
                        Button(action: { tap(recipe) }) {
                            recipeRow(recipe)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading) {
                            Button {
                                recipe.isFavorite.toggle()
                            } label: {
                                Label(recipe.isFavorite ? "Aus Favoriten" : "Favorit",
                                      systemImage: recipe.isFavorite ? "star.slash" : "star.fill")
                            }
                            .tint(.yellow)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                modelContext.delete(recipe)
                            } label: {
                                Label("Löschen", systemImage: "trash")
                            }
                            Button {
                                editingRecipe = recipe
                            } label: {
                                Label("Bearbeiten", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: { showBuilder = true }) {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showBuilder) {
            RecipeBuilderView()
        }
        .sheet(item: $editingRecipe) { recipe in
            RecipeBuilderView(recipe: recipe)
        }
        .sheet(item: $loggingRecipe) { recipe in
            LogRecipeSheet(recipe: recipe,
                           mealType: logContext?.mealType ?? .breakfast,
                           date: logContext?.date ?? Date()) {
                onLogged?()
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "book.closed")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Keine Rezepte gespeichert")
                .font(.headline)
            Text("Speichere wiederkehrende Mahlzeiten als Rezept und logge sie mit einem Tap.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button(action: { showBuilder = true }) {
                Label("Erstes Rezept anlegen", systemImage: "plus")
                    .padding(.horizontal)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 8)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func recipeRow(_ recipe: Recipe) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if recipe.isFavorite {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                    }
                    Text(recipe.name).font(.subheadline.weight(.semibold))
                }
                HStack(spacing: 8) {
                    Text("\(Int(recipe.totalCalories)) kcal").font(.caption).foregroundStyle(.secondary)
                    Text("·").foregroundStyle(.tertiary)
                    Text("\(recipe.ingredients.count) Zutat\(recipe.ingredients.count == 1 ? "" : "en")")
                        .font(.caption).foregroundStyle(.secondary)
                    if recipe.servingsYield != 1 {
                        Text("·").foregroundStyle(.tertiary)
                        Text(String(format: "%.0f Portionen", recipe.servingsYield))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if logContext != nil {
                Image(systemName: "plus.circle.fill").foregroundStyle(.orange)
            } else {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private func tap(_ recipe: Recipe) {
        if logContext != nil {
            loggingRecipe = recipe
        } else {
            editingRecipe = recipe
        }
    }
}
