import SwiftUI
import SwiftData

/// Shows up to 3 detected food combinations as one-tap recipe suggestions.
/// Rendered above the user's saved recipes in `RezepteView`. Each card has a
/// "Speichern" action (opens the builder pre-filled) and a "Skip" action that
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
        if !visibleCombos.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("VORSCHLÄGE")
                        .font(.appPill).tracking(1.5)
                        .foregroundStyle(Color.seaGlass)
                    Spacer()
                }
                Text("Aus deinem Log")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)

                ForEach(visibleCombos) { combo in
                    comboCard(combo)
                }
            }
            .padding(16)
            .premiumCard()
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private func comboCard(_ combo: SuggestedCombo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(titleFor(combo))
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("\(combo.count)×")
                    .font(.appNumericSm)
                    .foregroundStyle(Color.seaGlass)
            }

            Text(combo.foodNames.joined(separator: " · "))
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(2)

            HStack(spacing: 8) {
                Button {
                    saveAsRecipe(combo)
                } label: {
                    Label("Speichern", systemImage: "plus.circle.fill")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.seaGlass)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    dismiss(combo)
                } label: {
                    Text("Skip")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.bgTertiary)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.seaGlass.opacity(0.15), lineWidth: 0.5)
                )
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
        let byId = Dictionary(uniqueKeysWithValues: allFoodItems.map { ($0.id, $0) })
        let foods = combo.foodItemIds.compactMap { byId[$0] }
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
