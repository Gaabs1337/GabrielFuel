import Foundation
import SwiftData

struct MealLogSnapshot {
    let sourceDate: Date
    let entries: [LogEntry]
}

struct MealFoodSuggestion: Identifiable {
    let id: String
    let entry: LogEntry
    let distinctDays: Int
    let score: Double
}

/// Drives both the food database screen and the search tab inside AddFoodSheet.
/// Manages local filtering, OpenFoodFacts remote search (with 300ms debounce),
/// and converting OFF results into persisted `FoodItem` records.
@Observable
class FoodDatabaseViewModel {
    private struct LocalSearchKey {
        let name: String
        let normalizedName: String
        let matchKey: String
        let tokens: [String]
    }

    var searchText: String = ""
    var isSearchingOFF: Bool = false
    var offError: String?
    private var searchTask: Task<Void, Never>?
    /// Monotonic id bumped on each search trigger. The in-flight task captures its
    /// value and only commits results if it's still current — guards against a
    /// superseded slow response overwriting newer results when typing cycles back.
    private var searchId: UInt64 = 0
    private let offService = OpenFoodFactsService.shared
    private let catalog = GenericFoodCatalog.shared
    /// Normalized local names are cached by stable FoodItem id. The catalog was
    /// already indexed, but local foods were previously normalized several times
    /// for every keystroke — increasingly noticeable as supermarket imports grow.
    private var localSearchIndex: [UUID: LocalSearchKey] = [:]
    var results: [SearchResult] = []
    /// FoodItem ids the user has logged recently (score > 0). Drives the `isRecent`
    /// boost in the merged-search reranker. Set from the view alongside `recentItems`.
    var recentItemIds: Set<UUID> = []

    /// Frequency+recency score per FoodItem id from recent log history.
    /// Each log in the last `windowDays` contributes 1 (frequency) plus a recency
    /// bonus that decays linearly to 0 at the window edge. Higher = logged more/again recently.
    /// Pure & deterministic: pass `now` in (do NOT call Date() inside).
    static func recentLogScores(_ entries: [LogEntry], now: Date, windowDays: Int = 14) -> [UUID: Double] {
        let cal = Calendar.current
        guard let cutoff = cal.date(byAdding: .day, value: -windowDays, to: now) else { return [:] }
        var scores: [UUID: Double] = [:]
        let window = Double(windowDays)
        for e in entries {
            guard let id = e.foodItem?.id, e.createdAt >= cutoff else { continue }
            let ageDays = now.timeIntervalSince(e.createdAt) / 86_400
            let recency = max(0, (window - ageDays) / window)   // 1.0 today → 0 at edge
            scores[id, default: 0] += 1.0 + recency
        }
        return scores
    }

    /// The history shown before a search starts. This is intentionally derived from
    /// real LogEntry snapshots instead of FoodItem.updatedAt: importing or editing a
    /// food must never make it look as if it had been eaten. Each local food appears
    /// once with its newest logged amount. Snapshot-only entries (Quick-Add or a
    /// deleted FoodItem) remain repeatable and are deduplicated by their logged shape.
    static func recentLoggedEntries(
        _ entries: [LogEntry],
        mealType: MealType? = nil,
        limit: Int = 10
    ) -> [LogEntry] {
        guard limit > 0 else { return [] }
        // An undo deletes entries while a stale @Query array can still hold them;
        // reading a property of a deleted model traps in SwiftData.
        let entries = entries.filter { !$0.isDeleted }
        // Filter BEFORE deduplication. Otherwise a food last eaten at lunch would
        // incorrectly disappear from the breakfast history despite an older,
        // valid breakfast log existing.
        let scoped = mealType.map { meal in entries.filter { $0.mealType == meal } } ?? entries
        let sorted = scoped.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString > $1.id.uuidString
        }
        var seen = Set<String>()
        var result: [LogEntry] = []

        for entry in sorted {
            let key: String
            if let itemId = entry.foodItem?.id {
                key = "food:\(itemId.uuidString)"
            } else {
                let name = FoodTextNormalizer.matchKey(entry.foodName)
                let calories = Int((entry.calories * 10).rounded())
                let servings = Int((entry.servings * 1_000).rounded())
                key = "snapshot:\(name):\(calories):\(servings):\(entry.servingLabel ?? "")"
            }
            guard seen.insert(key).inserted else { continue }
            result.append(entry)
            if result.count == limit { break }
        }
        return result
    }

    /// Most recent occurrence of the selected meal before the target day. This is
    /// deliberately "last available" rather than strictly yesterday, so an empty
    /// Sunday still allows Monday to repeat Saturday's breakfast.
    static func mostRecentMeal(
        before targetDate: Date,
        mealType: MealType,
        from entries: [LogEntry],
        calendar: Calendar = .current
    ) -> MealLogSnapshot? {
        let targetDay = calendar.startOfDay(for: targetDate)
        let eligible = entries.filter {
            $0.mealType == mealType && calendar.startOfDay(for: $0.date) < targetDay
        }
        guard let sourceDay = eligible.map({ calendar.startOfDay(for: $0.date) }).max() else { return nil }
        let sourceEntries = eligible
            .filter { calendar.isDate($0.date, inSameDayAs: sourceDay) }
            .sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        return MealLogSnapshot(sourceDate: sourceDay, entries: sourceEntries)
    }

    /// Transparent, on-device suggestions from the user's own meal history. Each
    /// food contributes at most once per day; older occurrences decay with a
    /// 14-day half-life and affinity rewards foods strongly associated with this slot.
    static func foodSuggestions(
        for mealType: MealType,
        on targetDate: Date,
        from entries: [LogEntry],
        windowDays: Int = 42,
        minimumDays: Int = 2,
        limit: Int = 6,
        calendar: Calendar = .current
    ) -> [MealFoodSuggestion] {
        guard windowDays > 0, minimumDays > 0, limit > 0 else { return [] }
        let targetDay = calendar.startOfDay(for: targetDate)
        let cutoff = calendar.date(byAdding: .day, value: -windowDays, to: targetDay) ?? targetDay

        func key(for entry: LogEntry) -> String? {
            if let id = entry.foodItem?.id { return "food:\(id.uuidString)" }
            let name = FoodTextNormalizer.matchKey(entry.foodName)
            guard !name.isEmpty, name != FoodTextNormalizer.matchKey("Quick-Add") else { return nil }
            return "snapshot:\(name)"
        }

        let training = entries.filter {
            let day = calendar.startOfDay(for: $0.date)
            return day >= cutoff && day < targetDay
        }
        let currentKeys = Set(entries.compactMap { entry -> String? in
            guard entry.mealType == mealType,
                  calendar.isDate(entry.date, inSameDayAs: targetDay) else { return nil }
            return key(for: entry)
        })
        let allDaysByKey = Dictionary(grouping: training.compactMap { entry -> (String, Date)? in
            guard let key = key(for: entry) else { return nil }
            return (key, calendar.startOfDay(for: entry.date))
        }, by: \.0)

        let mealEntries = training.filter { $0.mealType == mealType }
        let byKey = Dictionary(grouping: mealEntries.compactMap { entry -> (String, LogEntry)? in
            key(for: entry).map { ($0, entry) }
        }, by: \.0)

        return byKey.compactMap { key, keyedEntries -> MealFoodSuggestion? in
            guard !currentKeys.contains(key) else { return nil }
            let rows = keyedEntries.map(\.1)
            let byDay = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.date) }
            guard byDay.count >= minimumDays else { return nil }
            let exemplars = byDay.values.compactMap { dayRows in
                dayRows.max { lhs, rhs in lhs.createdAt < rhs.createdAt }
            }
            guard let newest = exemplars.max(by: { $0.date < $1.date }) else { return nil }
            let decayedFrequency = exemplars.reduce(0.0) { partial, entry in
                let ageDays = max(0, targetDay.timeIntervalSince(calendar.startOfDay(for: entry.date)) / 86_400)
                return partial + pow(0.5, ageDays / 14)
            }
            let allDays = Set((allDaysByKey[key] ?? []).map(\.1)).count
            let affinity = allDays > 0 ? Double(byDay.count) / Double(allDays) : 1
            return MealFoodSuggestion(
                id: key,
                entry: newest,
                distinctDays: byDay.count,
                score: decayedFrequency * (0.75 + 0.25 * affinity)
            )
        }
        .sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.entry.date != $1.entry.date { return $0.entry.date > $1.entry.date }
            return FoodTextNormalizer.matchKey($0.entry.foodName) < FoodTextNormalizer.matchKey($1.entry.foodName)
        }
        .prefix(limit)
        .map { $0 }
    }

    /// Returns only items backed by a real recent log. The old implementation also
    /// returned unlogged foods via its updatedAt fallback, which made imports and
    /// edits leak into "recently used".
    func recentItems(from allItems: [FoodItem], scores: [UUID: Double] = [:], limit: Int = 10) -> [FoodItem] {
        allItems.filter { scores[$0.id] != nil }.sorted { a, b in
            let sa = scores[a.id] ?? 0, sb = scores[b.id] ?? 0
            if sa != sb { return sa > sb }
            return a.updatedAt > b.updatedAt
        }
        .prefix(limit)
        .map { $0 }
    }

    func favorites(from allItems: [FoodItem]) -> [FoodItem] {
        allItems.filter(\.isFavorite).sorted { $0.name < $1.name }
    }

    /// Builds a RankableCandidate for any result (favorites/recents from the local set).
    static func candidate(for result: SearchResult, favoriteIds: Set<UUID>, recentIds: Set<UUID> = []) -> RankableCandidate {
        switch result {
        case .generic(let g):
            return RankableCandidate(name: g.name, source: .generic, isFavorite: false, isRecent: false,
                                     novaGroup: g.novaGroup,
                                     isGenericCategory: g.isGenericStaple && g.category != nil,
                                     uniqueScansN: nil, completeness: nil)
        case .local(let f):
            return RankableCandidate(name: f.name, source: .local, isFavorite: f.isFavorite,
                                     isRecent: recentIds.contains(f.id),
                                     novaGroup: nil, isGenericCategory: false,
                                     uniqueScansN: nil, completeness: nil)
        case .off(let p):
            let generic = p.categoriesTags.contains { $0 == "en:fruits" || $0 == "en:vegetables" }
            let dach = p.countriesTags.contains { tag in
                let t = FoodTextNormalizer.normalize(tag)
                return t.contains("germany") || t.contains("deutschland") ||
                    t.contains("austria") || t.contains("oesterreich") ||
                    t.contains("switzerland") || t.contains("schweiz")
            }
            return RankableCandidate(name: p.displayName, source: .off, isFavorite: false, isRecent: false,
                                     novaGroup: p.novaGroup, isGenericCategory: generic,
                                     uniqueScansN: p.uniqueScansN, completeness: p.completeness,
                                     isDACH: dach)
        }
    }

    /// Merge the three sources by stable product identity, then rank. A display
    /// name is not an identity: different products can share it while carrying
    /// different nutrition values.
    static func mergeRankDedup(query: String, generic: [GenericFood],
                               local: [FoodItem], off: [OFFProduct],
                               recentIds: Set<UUID> = []) -> [SearchResult] {
        var deduped: [SearchResult] = local.map { .local($0) }
        var catalogIds = Set(local.compactMap(\.catalogId))
        var barcodes = Set(local.compactMap(\.barcode))
        var offIds = Set(local.compactMap(\.openFoodFactsId))
        for food in generic {
            if let barcode = food.barcode, barcodes.contains(barcode) { continue }
            guard catalogIds.insert(food.id).inserted else { continue }
            deduped.append(.generic(food))
            if let barcode = food.barcode { barcodes.insert(barcode) }
        }
        for product in off {
            if let barcode = product.barcode, barcodes.contains(barcode) { continue }
            if let id = product.offId, offIds.contains(id) { continue }
            // An unbarcoded OFF whole food with the same name and nutrition as a
            // curated staple adds no useful choice. Keep packaged variants and
            // foods whose calories or declared macros differ.
            if product.barcode == nil && generic.contains(where: { food in
                guard FoodTextNormalizer.matchKey(food.name) == FoodTextNormalizer.matchKey(product.displayName),
                      abs(food.kcal - product.caloriesPer100g) <= max(2, food.kcal * 0.02) else { return false }
                let pairs: [(Double?, Double?)] = [
                    (food.protein, product.proteinPer100g),
                    (food.carbs, product.carbsPer100g),
                    (food.fat, product.fatPer100g)
                ]
                return pairs.allSatisfy { expected, actual in
                    guard let expected, let actual else { return true }
                    return abs(expected - actual) <= 1
                }
            }) { continue }
            deduped.append(.off(product))
            if let barcode = product.barcode { barcodes.insert(barcode) }
            if let id = product.offId { offIds.insert(id) }
        }
        let favIds: Set<UUID> = Set(local.filter(\.isFavorite).map(\.id))
        return FoodSearchRanker.rank(query: query, items: deduped,
                                     name: { $0.displayName },
                                     candidate: { candidate(for: $0, favoriteIds: favIds, recentIds: recentIds) })
    }

    private func matchingLocalItems(query: String, from items: [FoodItem]) -> [FoodItem] {
        let liveIds = Set(items.map(\.id))
        if localSearchIndex.count != liveIds.count || !localSearchIndex.keys.allSatisfy(liveIds.contains) {
            localSearchIndex = localSearchIndex.filter { liveIds.contains($0.key) }
        }
        for item in items where localSearchIndex[item.id]?.name != item.name {
            localSearchIndex[item.id] = LocalSearchKey(
                name: item.name,
                normalizedName: FoodTextNormalizer.normalize(item.name),
                matchKey: FoodTextNormalizer.matchKey(item.name),
                tokens: FoodTextNormalizer.tokens(item.name)
            )
        }

        let normalizedQuery = FoodTextNormalizer.normalize(query)
        guard !normalizedQuery.isEmpty else { return [] }
        let queryKey = FoodTextNormalizer.matchKey(query)
        let queryTokens = FoodTextNormalizer.tokens(query)
        return items.filter { item in
            guard let key = localSearchIndex[item.id] else { return false }
            if key.normalizedName.contains(normalizedQuery) || key.matchKey == queryKey { return true }
            return !queryTokens.isEmpty && queryTokens.allSatisfy { queryToken in
                key.tokens.contains { $0.hasPrefix(queryToken) }
            }
        }
    }

    /// Synchronous local-first results (catalog + local SwiftData + bundled pack).
    /// Returns the catalog and offline-pack slices so `triggerOFFSearch` can reuse
    /// them when live OFF returns instead of scanning both datasets twice.
    @discardableResult
    func recomputeLocalFirst(localItems: [FoodItem]) -> (generic: [GenericFood], offline: [OFFProduct]) {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { results = []; return ([], []) }
        let generic = catalog.search(query)
        let local = matchingLocalItems(query: query, from: localItems)
        let offline = OfflineProductPack.shared.search(query)
        results = Self.mergeRankDedup(query: query, generic: generic, local: local, off: offline, recentIds: recentItemIds)
        return (generic, offline)
    }

    /// Debounced local-first + remote merge. Cancels the previous in-flight task
    /// on each keystroke. Local-first results show instantly (offline-safe); OFF merges in
    /// after the debounce. Skips the network call when offline.
    func triggerOFFSearch(isConnected: Bool, localItems: [FoodItem]) {
        searchTask?.cancel()
        isSearchingOFF = false
        offError = nil   // clear eagerly so a new query can't briefly show the prior error
        searchId &+= 1
        let myId = searchId
        let (generic, offline) = recomputeLocalFirst(localItems: localItems)   // instant, offline-safe
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, isConnected else { return }
        searchTask = Task {
            // Wait for a real pause instead of querying OFF for every intermediate
            // keystroke. Their public API explicitly discourages search-as-you-type.
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            let isCurrent = await MainActor.run {
                // Typing on may have replaced this search just before we got here.
                guard searchId == myId else { return false }
                isSearchingOFF = true
                offError = nil
                return true
            }
            guard isCurrent else { return }
            do {
                let off = try await offService.search(query: query)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query,
                          self.searchId == myId else { return } // stale response
                    // Resolve the current local matches on the main actor instead
                    // of capturing SwiftData model objects in a Sendable task.
                    let local = self.results.compactMap { result -> FoodItem? in
                        if case .local(let item) = result { return item }
                        return nil
                    }
                    self.results = Self.mergeRankDedup(query: query, generic: generic, local: local,
                                                       off: offline + off, recentIds: self.recentItemIds)
                    self.offError = nil
                    self.isSearchingOFF = false
                }
            } catch {
                // A search cancelled by a newer keystroke isn't an error — the
                // superseding task will drive the UI. Don't flash the
                // "nicht erreichbar" banner for it.
                if Task.isCancelled { return }
                let message: String
                if case OFFError.rateLimited = error {
                    message = "Zu viele Anfragen – gleich nochmal versuchen"
                } else {
                    message = "OpenFoodFacts nicht erreichbar"
                }
                await MainActor.run {
                    guard self.searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query,
                          self.searchId == myId else { return }
                    self.offError = message
                    self.isSearchingOFF = false
                }
            }
        }
    }

    func lookupBarcode(_ barcode: String) async throws -> OFFProduct {
        try await offService.lookup(barcode: barcode)
    }

    /// Local-first barcode resolution. Products created after a failed scan keep
    /// their barcode, so the next scan works instantly and without a network.
    func localItem(barcode: String, context: ModelContext) -> FoodItem? {
        var descriptor = FetchDescriptor<FoodItem>(
            predicate: #Predicate { $0.barcode == barcode }
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    /// Returns the already-imported `FoodItem` for this OFF product, if any.
    /// `openFoodFactsId` exists exactly for this dedup but was never checked —
    /// re-scanning a daily product created an identical FoodItem every time.
    private func existingItem(matching product: OFFProduct, in context: ModelContext) -> FoodItem? {
        if let bc = product.barcode, !bc.isEmpty {
            var d = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.barcode == bc })
            d.fetchLimit = 1
            if let hit = (try? context.fetch(d))?.first { return hit }
        }
        if let oid = product.offId, !oid.isEmpty {
            var d = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.openFoodFactsId == oid })
            d.fetchLimit = 1
            if let hit = (try? context.fetch(d))?.first { return hit }
        }
        return nil
    }

    /// Converts an OFF product into a local `FoodItem` and inserts it into the model
    /// context — or returns the existing item when the product was imported before.
    /// Stores the OFF per-100 base directly (lossless) + a parsed named serving option.
    func createFoodItem(from product: OFFProduct, context: ModelContext) -> FoodItem {
        if let existing = existingItem(matching: product, in: context) {
            // A fresh *live* OFF lookup refreshes nutrition values (so a corrected
            // re-scanned product repairs an already-imported row), while an older
            // bundled offline-pack row never overwrites a live-fetched local item.
            // Preserve manually-created/user-edited foods completely.
            if existing.source == .openFoodFacts && !product.isBundled {
                existing.caloriesPer100 = product.caloriesPer100g
                if let value = product.proteinPer100g { existing.proteinPer100 = value }
                if let value = product.carbsPer100g { existing.carbsPer100 = value }
                if let value = product.fatPer100g { existing.fatPer100 = value }
                if let value = product.sugarPer100g { existing.sugarPer100 = value }
                if let value = product.fiberPer100g { existing.fiberPer100 = value }
                if let value = product.saltPer100g { existing.saltPer100 = value }
                existing.barcode = existing.barcode ?? product.barcode
                existing.openFoodFactsId = existing.openFoodFactsId ?? product.offId
                existing.imageURL = product.imageURL ?? existing.imageURL

                // Update or append a newly supplied package serving without creating
                // duplicate identically named options.
                let parsed = PortionSource.parseServing(product.servingSize)
                if let grams = parsed.grams, grams > 0 {
                    let label = parsed.unitLabel ?? "Portion"
                    if let sameNameIdx = existing.servingOptions.firstIndex(where: { $0.name == label }) {
                        if abs(existing.servingOptions[sameNameIdx].gramEquivalent - grams) >= 0.01 {
                            existing.servingOptions[sameNameIdx].gramEquivalent = grams
                        }
                    } else {
                        existing.servingOptions.append(
                            ServingOption(name: label, gramEquivalent: grams)
                        )
                    }
                }
            }
            existing.updatedAt = Date()
            return existing
        }
        let parsed = PortionSource.parseServing(product.servingSize)
        var options = [ServingOption(name: parsed.baseUnit, gramEquivalent: 1)]
        var defaultIndex = 0
        if let g = parsed.grams, g > 0 {
            options.append(ServingOption(name: parsed.unitLabel ?? "Portion", gramEquivalent: g))
            defaultIndex = 1
        }
        let item = FoodItem(
            name: product.displayName,
            caloriesPer100: product.caloriesPer100g,
            baseUnit: parsed.baseUnit,
            proteinPer100: product.proteinPer100g,
            carbsPer100: product.carbsPer100g,
            fatPer100: product.fatPer100g,
            sugarPer100: product.sugarPer100g,
            fiberPer100: product.fiberPer100g,
            saltPer100: product.saltPer100g,
            servingOptions: options,
            defaultServingIndex: defaultIndex,
            barcode: product.barcode,
            openFoodFactsId: product.offId,
            imageURL: product.imageURL,
            source: .openFoodFacts
        )
        context.insert(item)
        return item
    }

    /// Materializes a catalog food into a persisted FoodItem (or returns the existing one).
    func createFoodItem(from food: GenericFood, context: ModelContext) -> FoodItem {
        if let barcode = food.barcode,
           let existing = localItem(barcode: barcode, context: context) {
            return existing
        }
        if !food.id.isEmpty {
            let id: String? = food.id
            var d = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.catalogId == id })
            d.fetchLimit = 1
            if let hit = (try? context.fetch(d))?.first { return hit }
        }
        let item = makeFoodItem(from: food)
        context.insert(item)
        return item
    }

    /// Fast food was shipped with a "Portion (100 g)" placeholder, so a Big Mac
    /// counted as 231 kcal. Foods imported back then get the real serving as their
    /// default; the old option stays, because logged entries refer to it.
    static func upgradePlaceholderServings(context: ModelContext, catalog: [GenericFood] = GenericFoodCatalog.shared.all) {
        let imported = ((try? context.fetch(FetchDescriptor<FoodItem>(predicate: #Predicate { $0.catalogId != nil }))) ?? [])
            .filter { item in
                item.catalogId?.hasPrefix("ff-") == true
                    && item.servingOptions.indices.contains(item.defaultServingIndex)
                    && ["Portion (100 g)", "100 ml"].contains(item.servingOptions[item.defaultServingIndex].name)
            }
        guard !imported.isEmpty else { return }
        let byId = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in imported {
            guard let food = item.catalogId.flatMap({ byId[$0] }),
                  let name = food.defaultServingName, let grams = food.defaultServingGrams, grams != 100,
                  !item.servingOptions.contains(where: { $0.name == name }) else { continue }
            item.servingOptions.append(ServingOption(name: name, gramEquivalent: grams))
            item.defaultServingIndex = item.servingOptions.count - 1
        }
        try? context.save()
    }

    /// An unattached item for the portion preview. Opening or cancelling it never writes data.
    func makeFoodItem(from food: GenericFood) -> FoodItem {
        var options = [ServingOption(name: food.baseUnit, gramEquivalent: 1)]
        var defaultIndex = 0
        if let name = food.defaultServingName, let g = food.defaultServingGrams, g > 0 {
            options.append(ServingOption(name: name, gramEquivalent: g))
            defaultIndex = 1
        }
        let item = FoodItem(
            name: food.name, caloriesPer100: food.kcal, baseUnit: food.baseUnit,
            proteinPer100: food.protein, carbsPer100: food.carbs, fatPer100: food.fat,
            sugarPer100: food.sugar, fiberPer100: food.fiber, saltPer100: food.salt,
            servingOptions: options, defaultServingIndex: defaultIndex,
            barcode: food.barcode, catalogId: food.id, source: .generic
        )
        return item
    }

    func clearSearch() {
        searchText = ""
        results = []
        offError = nil
        searchTask?.cancel()
    }
}
