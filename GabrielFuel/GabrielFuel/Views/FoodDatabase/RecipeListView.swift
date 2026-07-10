import SwiftUI
import SwiftData

/// Browse all saved meals. Tap to log/edit, trailing "+" logs one portion
/// instantly, swipe to favorite or delete, toolbar "+" creates a new one.
/// Used as the body of the top-level `RezepteView` tab and as the content of
/// the "Mahlzeit" tab in AddFoodSheet.
struct RecipeListView: View {
    enum EmptyStateStyle {
        case full
        case compact
    }

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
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
    let emptyStateStyle: EmptyStateStyle

    init(
        logContext: (MealType, Date)? = nil,
        onLogged: (() -> Void)? = nil,
        emptyStateStyle: EmptyStateStyle = .full
    ) {
        self.logContext = logContext
        self.onLogged = onLogged
        self.emptyStateStyle = emptyStateStyle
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
                            .tint(Color.seaGlass)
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
                            .tint(Color.seaGlass)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: { showBuilder = true }) {
                    Image(systemName: "plus")
                        .foregroundStyle(Color.seaGlass)
                }
                .accessibilityLabel("Neue Mahlzeit anlegen")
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
        if emptyStateStyle == .compact {
            Button(action: { showBuilder = true }) {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.seaGlass)
                        .frame(width: 38, height: 38)
                        .background(Color.seaGlass.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Eigene Mahlzeit anlegen")
                            .font(.appHeadline)
                            .foregroundStyle(Color.textPrimary)
                        Text("Einmal speichern, danach mit einem Tap loggen")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.appCaption.weight(.bold))
                        .foregroundStyle(Color.textTertiary)
                }
                .padding(14)
                .premiumCard()
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.top, 4)
        } else {
            VStack(spacing: 14) {
                Image(systemName: "book.closed")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.textSecondary)
                Text("Keine Mahlzeiten gespeichert")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Text("Speichere wiederkehrende Mahlzeiten und logge sie mit einem Tap.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button(action: { showBuilder = true }) {
                    Label("Erste Mahlzeit anlegen", systemImage: "plus")
                        .font(.appHeadline)
                        .padding(.horizontal)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.seaGlass)
                .padding(.top, 8)
            }
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func recipeRow(_ recipe: Recipe) -> some View {
        HStack(spacing: 12) {
            FoodThumbnail(foodName: recipe.name, mealContext: nil, size: 44)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if recipe.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.appCaption)
                            .foregroundStyle(Color.seaGlass)
                    }
                    Text(recipe.name)
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                }
                HStack(spacing: 8) {
                    Text("\(Int(recipe.totalCalories).formatted()) kcal")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                    Text("·").foregroundStyle(Color.textTertiary)
                    Text("\(recipe.ingredients.count) Zutat\(recipe.ingredients.count == 1 ? "" : "en")")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                    if recipe.servingsYield != 1 {
                        Text("·").foregroundStyle(Color.textTertiary)
                        Text(String(format: "%.0f Portionen", recipe.servingsYield))
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
            Spacer()
            // One-tap log of a single portion — the meal-template promise.
            // Row tap still opens the portion sheet (log mode) or editor (browse).
            Button {
                quickLog(recipe)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.seaGlass)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(recipe.name) sofort loggen")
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

    /// Logs exactly one portion without any sheet. In log mode the meal/date come
    /// from the context; in browse mode (Mahlzeiten tab) it targets today's
    /// time-of-day meal slot.
    private func quickLog(_ recipe: Recipe) {
        let meal = logContext?.mealType ?? MealType.suggestedForCurrentTime()
        let date = logContext?.date ?? Date()
        recipe.lastUsedAt = Date()
        FoodLogger.log(
            foodName: recipe.name,
            servings: 1,
            servingLabel: nil,
            calories: recipe.caloriesPerServing,
            protein: recipe.proteinPerServing,
            carbs: recipe.carbsPerServing,
            fat: recipe.fatPerServing,
            mealType: meal,
            date: date,
            context: modelContext,
            healthKit: healthKitService,
            settings: modelContext.ensuredUserSettings(from: settings)
        )
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onLogged?()
    }
}
