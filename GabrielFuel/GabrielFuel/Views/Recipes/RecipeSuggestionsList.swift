import SwiftUI
import SwiftData

/// Shows up to 3 detected food combinations as one-tap recipe suggestions.
/// Rendered above the user's saved recipes in `RezepteView`. Each card has a
/// "Speichern" action (opens the builder pre-filled) and an unobtrusive dismiss action that
/// snoozes the combo for 30 days via `dismissedCombosJSON` AppStorage.
struct RecipeSuggestionsList: View {
    let entries: [LogEntry]
    let existingRecipes: [Recipe]
    let allFoodItems: [FoodItem]
    let onCreateFromCombo: ([FoodItem]) -> Void

    /// JSON-encoded `[fingerprint: ISO8601 date]`. Stored as a single string in
    /// UserDefaults so we don't need a SchemaV2 migration to ship dismissal
    /// memory.
    @AppStorage("dismissedRecipeCombos") private var dismissedCombosJSON: String = "{}"

    private var dismissed: [String: Date] {
        guard let data = dismissedCombosJSON.data(using: .utf8) else { return [:] }
        return (try? JSONDecoder().decode([String: Date].self, from: data)) ?? [:]
    }

    private var visibleCombos: [SuggestedCombo] {
        let detected = RecipeSuggestionService.detectCombos(from: entries)
        let withoutExisting = RecipeSuggestionService.excludingExistingRecipes(detected, recipes: existingRecipes)
        let final = RecipeSuggestionService.excludingDismissed(withoutExisting, dismissed: dismissed)
        return Array(final.prefix(3))
    }

    var body: some View {
        let combos = visibleCombos
        if !combos.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vorschläge")
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                    Text("Häufig gemeinsam geloggt")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }

                ForEach(combos, id: \.fingerprint) { combo in
                    comboCard(combo)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private func comboCard(_ combo: SuggestedCombo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // The foods are the identity of a combo; two "Dein Abendessen"
            // cards side by side were indistinguishable.
            HStack(alignment: .center, spacing: 12) {
                IngredientStack(names: combo.foodNames, fallback: titleFor(combo))
                VStack(alignment: .leading, spacing: 2) {
                    Text(combo.foodNames.joined(separator: " + "))
                        .font(.appBody.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(2)
                    Text("\(titleFor(combo)) · \(combo.count)× in 2 Wochen")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button {
                    saveAsRecipe(combo)
                } label: {
                    Label("Als Mahlzeit speichern", systemImage: "plus.circle.fill")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.seaGlass)
                }
                .buttonStyle(PremiumPressStyle())

                Spacer()

                Button {
                    dismiss(combo)
                } label: {
                    Text("Ausblenden")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textTertiary)
                }
                .buttonStyle(PremiumPressStyle())
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(Color.bgSecondary.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.22), lineWidth: 0.5)
                )
                .overlay(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill((combo.typicalMeal?.pair.bg ?? Color.seaGlass).opacity(0.72))
                        .frame(width: 3)
                        .padding(.vertical, 12)
                }
        )
    }

    private func titleFor(_ combo: SuggestedCombo) -> String {
        if let meal = combo.typicalMeal {
            return "Dein \(meal.rawValue)"
        }
        return "Wiederkehrende Kombo"
    }

    /// Resolves the combo's FoodItem IDs to live `FoodItem` instances from the
    /// passed-in catalog, then hands them up to the parent for builder pre-fill.
    /// Any IDs that can't be resolved (item deleted between detection and tap)
    /// are silently dropped.
    private func saveAsRecipe(_ combo: SuggestedCombo) {
        // The relationship objects already present on matching log entries are
        // the strongest fallback while an @Query refresh is still settling.
        let candidates = allFoodItems + entries.compactMap(\.foodItem)
        let byId = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Resolve by the stable relationship id first. A name fallback keeps
        // suggestions actionable when a migrated/reseeded log still carries the
        // food snapshot but SwiftData has refreshed the related FoodItem id.
        let foods = zip(combo.foodItemIds, combo.foodNames).compactMap { id, name in
            byId[id] ?? candidates.first {
                $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
            }
        }
        guard !foods.isEmpty else { return }
        onCreateFromCombo(foods)
    }

    private func dismiss(_ combo: SuggestedCombo) {
        var current = dismissed
        current[combo.fingerprint] = Date()
        if let data = try? JSONEncoder().encode(current),
           let s = String(data: data, encoding: .utf8) {
            dismissedCombosJSON = s
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
