import Foundation
import SwiftData

/// Drives both the food database screen and the search tab inside AddFoodSheet.
/// Manages local filtering, OpenFoodFacts remote search (with 300ms debounce),
/// and converting OFF results into persisted `FoodItem` records.
@Observable
class FoodDatabaseViewModel {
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

    /// Returns the most-recently-used items, ranked by a frequency+recency `score`
    /// (desc), falling back to `updatedAt` for ties / unscored items. Shown above search results.
    func recentItems(from allItems: [FoodItem], scores: [UUID: Double] = [:], limit: Int = 10) -> [FoodItem] {
        allItems.sorted { a, b in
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
                                     novaGroup: g.novaGroup, isGenericCategory: g.category != nil,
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

    /// Merge the three sources, drop cross-source duplicates (prefer local (user's own) > generic > off),
    /// then rank. Pure & static for testability.
    static func mergeRankDedup(query: String, generic: [GenericFood],
                               local: [FoodItem], off: [OFFProduct],
                               recentIds: Set<UUID> = []) -> [SearchResult] {
        var byKey: [String: SearchResult] = [:]
        func key(_ name: String) -> String { FoodTextNormalizer.matchKey(name) }
        for f in local   { byKey[key(f.name)] = byKey[key(f.name)] ?? .local(f) }
        for g in generic { byKey[key(g.name)] = byKey[key(g.name)] ?? .generic(g) }
        for p in off     { byKey[key(p.displayName)] = byKey[key(p.displayName)] ?? .off(p) }
        let deduped = Array(byKey.values)
        let favIds: Set<UUID> = Set(local.filter(\.isFavorite).map(\.id))
        return FoodSearchRanker.rank(query: query, items: deduped,
                                     name: { $0.displayName },
                                     candidate: { candidate(for: $0, favoriteIds: favIds, recentIds: recentIds) })
    }

    /// Synchronous local-first results (catalog + local SwiftData). Call on every keystroke.
    func recomputeLocalFirst(localItems: [FoodItem]) {
        guard !searchText.isEmpty else { results = []; return }
        let generic = catalog.search(searchText)
        let local = localItems.filter { FoodTextNormalizer.matches(query: searchText, candidate: $0.name) }
        results = Self.mergeRankDedup(query: searchText, generic: generic, local: local, off: [], recentIds: recentItemIds)
    }

    /// Debounced (350ms) local-first + remote merge. Cancels the previous in-flight task
    /// on each keystroke. Local-first results show instantly (offline-safe); OFF merges in
    /// after the debounce. Skips the network call when offline.
    func triggerOFFSearch(isConnected: Bool, localItems: [FoodItem]) {
        searchTask?.cancel()
        offError = nil   // clear eagerly so a new query can't briefly show the prior error
        searchId &+= 1
        let myId = searchId
        recomputeLocalFirst(localItems: localItems)   // instant, offline-safe
        guard !searchText.isEmpty, isConnected else { return }
        // Pin the query NOW: the network await reads state later, and a slow
        // response for an old query must never overwrite results of a newer one.
        let query = searchText
        let generic = catalog.search(query)
        let local = localItems.filter { FoodTextNormalizer.matches(query: query, candidate: $0.name) }
        searchTask = Task {
            // Wait for a real pause instead of querying OFF for every intermediate
            // keystroke. Their public API explicitly discourages search-as-you-type.
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { isSearchingOFF = true; offError = nil }
            do {
                let off = try await offService.search(query: query)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.searchText == query, self.searchId == myId else { return } // stale response
                    self.results = Self.mergeRankDedup(query: query, generic: generic, local: local, off: off,
                                                       recentIds: self.recentItemIds)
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
                    guard self.searchText == query, self.searchId == myId else { return }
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
            // Backfill secondary nutrients added after the item was first imported.
            existing.sugarPer100 = existing.sugarPer100 ?? product.sugarPer100g
            existing.fiberPer100 = existing.fiberPer100 ?? product.fiberPer100g
            existing.saltPer100 = existing.saltPer100 ?? product.saltPer100g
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
    /// Mirrors createFoodItem(from: OFFProduct). Generic foods enter the store only on log.
    func createFoodItem(from food: GenericFood, context: ModelContext) -> FoodItem {
        if !food.id.isEmpty {
            let id: String? = food.id
            var d = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.catalogId == id })
            d.fetchLimit = 1
            if let hit = (try? context.fetch(d))?.first { return hit }
        }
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
            catalogId: food.id, source: .generic
        )
        context.insert(item)
        return item
    }

    func clearSearch() {
        searchText = ""
        results = []
        offError = nil
        searchTask?.cancel()
    }
}
