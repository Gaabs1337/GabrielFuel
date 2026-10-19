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

    enum PresentationStyle {
        case list
        case embedded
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
    /// Receives one-tap logs that should expose an undo affordance in the parent.
    let onQuickLogged: ((LogEntry, String) -> Void)?
    /// When embedded in the food composer, prepare a recipe instead of writing it immediately.
    let onPrepare: ((FoodLogDraft) -> Void)?
    let emptyStateStyle: EmptyStateStyle
    let showsCreateToolbar: Bool
    let presentationStyle: PresentationStyle

    init(
        logContext: (MealType, Date)? = nil,
        onLogged: (() -> Void)? = nil,
        onQuickLogged: ((LogEntry, String) -> Void)? = nil,
        onPrepare: ((FoodLogDraft) -> Void)? = nil,
        emptyStateStyle: EmptyStateStyle = .full,
        showsCreateToolbar: Bool = true,
        presentationStyle: PresentationStyle = .list
    ) {
        self.logContext = logContext
        self.onLogged = onLogged
        self.onQuickLogged = onQuickLogged
        self.onPrepare = onPrepare
        self.emptyStateStyle = emptyStateStyle
        self.showsCreateToolbar = showsCreateToolbar
        self.presentationStyle = presentationStyle
    }

    @State private var loggingRecipe: Recipe? = nil
    @State private var saveError = false

    var body: some View {
        VStack(spacing: 0) {
            if recipes.isEmpty {
                emptyState
            } else if presentationStyle == .embedded {
                embeddedRecipes
            } else {
                recipeList
            }
        }
        .toolbar {
            if showsCreateToolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: { showBuilder = true }) {
                        Image(systemName: "plus")
                            .foregroundStyle(Color.seaGlass)
                    }
                    .accessibilityLabel("Neue Mahlzeit anlegen")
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
                           date: logContext?.date ?? Date(),
                           onPrepare: onPrepare) {
                onLogged?()
            }
        }
        .alert("Mahlzeit konnte nicht gespeichert werden", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Bitte versuche es erneut.")
        }
    }

    private var recipeList: some View {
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

    /// The top-level Mahlzeiten tab already owns the page scroll. Rendering a
    /// second `List` inside it causes competing gestures and a visually unrelated
    /// system surface, so saved meals use compact native-feeling cards here.
    private var embeddedRecipes: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Deine Mahlzeiten")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Text("\(recipes.count) gespeichert · Favoriten zuerst")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)

            ForEach(recipes) { recipe in
                embeddedRecipeRow(recipe)
                    .padding(.horizontal, 16)
            }
        }
    }

    private func embeddedRecipeRow(_ recipe: Recipe) -> some View {
        HStack(spacing: 10) {
            Button(action: { tap(recipe) }) {
                HStack(spacing: 12) {
                    FoodThumbnail(foodName: recipe.name, mealContext: nil, size: 44)
                    recipeSummary(recipe)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                quickLog(recipe)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.seaGlass)
                    .frame(width: 34, height: 34)
                    .background(Color.seaGlass.opacity(0.14))
                    .clipShape(Circle())
            }
            .buttonStyle(PremiumPressStyle())
            .accessibilityLabel("\(recipe.name) sofort loggen")

            Menu {
                Button {
                    recipe.isFavorite.toggle()
                } label: {
                    Label(recipe.isFavorite ? "Aus Favoriten entfernen" : "Als Favorit markieren",
                          systemImage: recipe.isFavorite ? "star.slash" : "star")
                }
                Button {
                    editingRecipe = recipe
                } label: {
                    Label("Bearbeiten", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    modelContext.delete(recipe)
                } label: {
                    Label("Löschen", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Aktionen für \(recipe.name)")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.bgSecondary.opacity(0.72))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.themeBorder.opacity(0.22), lineWidth: 0.5)
                }
        )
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
            recipeSummary(recipe)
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

    private func recipeSummary(_ recipe: Recipe) -> some View {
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
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Text("\(Int(recipe.caloriesPerServing.rounded()).formatted()) kcal")
                    .font(.appNumericSm)
                    .foregroundStyle(Color.textSecondary)
                if recipe.servingsYield != 1 {
                    Text("pro Portion")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
                Text("·")
                    .foregroundStyle(Color.textTertiary)
                Text("\(recipe.ingredients.count) Zutat\(recipe.ingredients.count == 1 ? "" : "en")")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
            .lineLimit(1)
        }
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
        let draft = FoodLogDraft(
            recipe: recipe,
            foodName: recipe.name,
            servings: 1,
            servingLabel: "Portion",
            calories: recipe.caloriesPerServing,
            protein: recipe.proteinPerServing,
            carbs: recipe.carbsPerServing,
            fat: recipe.fatPerServing,
            mealType: meal,
            date: date
        )
        if let onPrepare {
            onPrepare(draft)
            onLogged?()
            return
        }
        guard let entry = FoodLogger.logBatch(
            [draft],
            context: modelContext,
            healthKit: healthKitService,
            settings: modelContext.ensuredUserSettings(from: settings),
            healthKitDelay: onQuickLogged == nil ? nil : .seconds(4)
        ).first else {
            saveError = true
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onQuickLogged?(entry, "\(recipe.name) hinzugefügt")
        onLogged?()
    }
}
