import Foundation

/// A repeating food combination detected in the user's log history. Surfaced on
/// the Rezepte tab as a one-tap-to-save prompt — the smart-suggest path we
/// chose over generic template recipes during Wave 3 brainstorming.
struct SuggestedCombo: Identifiable, Equatable {
    let id: UUID
    /// FoodItem IDs that make up this combo, sorted ascending so two equivalent
    /// combos always share the same fingerprint regardless of detection order.
    let foodItemIds: [UUID]
    /// Snapshot of food names for display, in the same order as `foodItemIds`.
    let foodNames: [String]
    /// Number of distinct days the combo was observed in the detection window.
    let count: Int
    let lastSeen: Date
    /// Most common meal slot the combo was logged in — drives the default suggestion
    /// title ("Dein Frühstück", "Dein Mittagessen", …).
    let typicalMeal: MealType?

    /// Stable identifier used to remember dismissals across launches. Same combo
    /// → same fingerprint → respect a previous "skip".
    var fingerprint: String { foodItemIds.map(\.uuidString).joined(separator: "|") }

    static func == (lhs: SuggestedCombo, rhs: SuggestedCombo) -> Bool {
        lhs.fingerprint == rhs.fingerprint
    }
}

enum RecipeSuggestionService {
    private struct ComboStat {
        var ids: [UUID]
        var names: [String]
        var days: Set<Date>
        var meals: [MealType]
        var lastSeen: Date
    }

    /// Scans the user's recent logs for food sets that co-occur in the same meal
    /// slot across multiple days. A combo qualifies when:
    ///   • it contains ≥2 *distinct* FoodItems (Quick-Add entries with no
    ///     foodItem reference are ignored — they can't become recipe ingredients)
    ///   • it appears in ≥`minOccurrences` distinct days inside `windowDays`
    /// Returns combos sorted by occurrence count desc.
    static func detectCombos(
        from entries: [LogEntry],
        windowDays: Int = 14,
        minOccurrences: Int = 3,
        now: Date = Date()
    ) -> [SuggestedCombo] {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -windowDays, to: now) ?? now
        let recent = entries.filter { $0.date >= cutoff && $0.foodItem != nil }

        // Group entries by (day, mealType). A combo == the set of distinct
        // FoodItems eaten together in one meal on one day.
        let grouped = Dictionary(grouping: recent) { e -> String in
            let dayKey = cal.startOfDay(for: e.date).timeIntervalSince1970
            return "\(dayKey)|\(e.mealType.rawValue)"
        }

        var stats: [String: ComboStat] = [:]
        for (_, mealEntries) in grouped {
            var idToName: [UUID: String] = [:]
            for e in mealEntries {
                guard let item = e.foodItem else { continue }
                idToName[item.id] = e.foodName
            }
            guard idToName.count >= 2 else { continue }
            let sortedIds = idToName.keys.sorted { $0.uuidString < $1.uuidString }
            let fingerprint = sortedIds.map(\.uuidString).joined(separator: "|")
            let names = sortedIds.map { idToName[$0] ?? "?" }
            let day = cal.startOfDay(for: mealEntries[0].date)
            let mealType = mealEntries[0].mealType

            if var existing = stats[fingerprint] {
                existing.days.insert(day)
                existing.meals.append(mealType)
                existing.lastSeen = max(existing.lastSeen, day)
                stats[fingerprint] = existing
            } else {
                stats[fingerprint] = ComboStat(
                    ids: sortedIds,
                    names: names,
                    days: [day],
                    meals: [mealType],
                    lastSeen: day
                )
            }
        }

        return stats
            .compactMap { (_, stat) -> SuggestedCombo? in
                guard stat.days.count >= minOccurrences else { return nil }
                let mealCounts = stat.meals.reduce(into: [MealType: Int]()) { acc, m in
                    acc[m, default: 0] += 1
                }
                let typicalMeal = mealCounts.max(by: {
                    ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue)
                })?.key
                return SuggestedCombo(
                    id: UUID(),
                    foodItemIds: stat.ids,
                    foodNames: stat.names,
                    count: stat.days.count,
                    lastSeen: stat.lastSeen,
                    typicalMeal: typicalMeal
                )
            }
            // Ties need a fixed order, or the suggestions reshuffle on every redraw.
            .sorted { ($0.count, $0.lastSeen, $1.fingerprint) > ($1.count, $1.lastSeen, $0.fingerprint) }
    }

    /// Drops combos that the user has already saved as a recipe — we match on
    /// the exact set of ingredient FoodItem IDs. A recipe with the same combo
    /// is the success state; suggesting it again would be noise.
    static func excludingExistingRecipes(_ combos: [SuggestedCombo], recipes: [Recipe]) -> [SuggestedCombo] {
        let existingSets: Set<String> = Set(recipes.compactMap { recipe in
            // A set: a meal may list the same food twice, combos never do.
            let ids = Set(recipe.ingredients.compactMap { $0.foodItem?.id })
            guard ids.count >= 2 else { return nil }
            return ids.sorted { $0.uuidString < $1.uuidString }.map(\.uuidString).joined(separator: "|")
        })
        return combos.filter { !existingSets.contains($0.fingerprint) }
    }

    /// Drops combos that were dismissed within the snooze window (default 30
    /// days). `dismissed` maps fingerprint → dismissal timestamp.
    static func excludingDismissed(
        _ combos: [SuggestedCombo],
        dismissed: [String: Date],
        snoozeDays: Int = 30,
        now: Date = Date()
    ) -> [SuggestedCombo] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -snoozeDays, to: now) ?? now
        return combos.filter { combo in
            guard let dismissedAt = dismissed[combo.fingerprint] else { return true }
            return dismissedAt < cutoff
        }
    }

    /// The single combo to surface inline for `slot` on Home: the highest-count
    /// visible combo whose `typicalMeal == slot`, but only when `slot` has no
    /// entries logged yet today. Returns nil when the slot is already filled or
    /// no visible combo belongs to that slot. Pure — drives the proactive
    /// one-tap combo card.
    static func suggestion(
        for slot: MealType,
        from combos: [SuggestedCombo],
        filledSlots: Set<MealType>
    ) -> SuggestedCombo? {
        guard !filledSlots.contains(slot) else { return nil }
        return combos.filter { $0.typicalMeal == slot }.max(by: { $0.count < $1.count })
    }
}
