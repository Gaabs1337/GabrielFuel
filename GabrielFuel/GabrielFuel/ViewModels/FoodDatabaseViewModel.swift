import Foundation
import SwiftData

/// Drives both the food database screen and the search tab inside AddFoodSheet.
/// Manages local filtering, OpenFoodFacts remote search (with 300ms debounce),
/// and converting OFF results into persisted `FoodItem` records.
@Observable
class FoodDatabaseViewModel {
    var searchText: String = ""
    var offResults: [OFFProduct] = []
    var isSearchingOFF: Bool = false
    var offError: String?
    private var searchTask: Task<Void, Never>?
    private let offService = OpenFoodFactsService.shared

    /// Case-insensitive contains-search on the local database, with favorites sorted first.
    func search(localItems: [FoodItem], isConnected: Bool) -> [FoodItem] {
        guard !searchText.isEmpty else { return [] }
        let q = searchText.lowercased()
        return localItems.filter { $0.name.lowercased().contains(q) }
            .sorted { a, b in
                if a.isFavorite != b.isFavorite { return a.isFavorite }
                return a.name < b.name
            }
    }

    /// Returns the most-recently-logged items, ranked by `updatedAt`. Shown above search results.
    func recentItems(from allItems: [FoodItem], limit: Int = 10) -> [FoodItem] {
        allItems.sorted { $0.updatedAt > $1.updatedAt }
            .prefix(limit)
            .map { $0 }
    }

    func favorites(from allItems: [FoodItem]) -> [FoodItem] {
        allItems.filter(\.isFavorite).sorted { $0.name < $1.name }
    }

    /// Debounced (300ms) remote search. Cancels the previous in-flight task on each keystroke.
    /// Skips the network call when offline.
    func triggerOFFSearch(isConnected: Bool) {
        searchTask?.cancel()
        guard !searchText.isEmpty, isConnected else {
            offResults = []
            return
        }
        // Pin the query NOW: the network await reads state later, and a slow
        // response for an old query must never overwrite results of a newer one.
        let query = searchText
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { isSearchingOFF = true; offError = nil }
            do {
                let results = try await offService.search(query: query)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.searchText == query else { return } // stale response
                    self.offResults = results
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
                    guard self.searchText == query else { return }
                    self.offError = message
                    self.isSearchingOFF = false
                }
            }
        }
    }

    func lookupBarcode(_ barcode: String) async throws -> OFFProduct {
        try await offService.lookup(barcode: barcode)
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
            name: product.name,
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

    func clearSearch() {
        searchText = ""
        offResults = []
        searchTask?.cancel()
    }
}
