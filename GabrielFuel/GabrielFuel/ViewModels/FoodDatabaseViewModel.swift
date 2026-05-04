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
    private let offService = OpenFoodFactsService()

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
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { isSearchingOFF = true; offError = nil }
            do {
                let results = try await offService.search(query: searchText)
                await MainActor.run {
                    self.offResults = results
                    self.isSearchingOFF = false
                }
            } catch {
                await MainActor.run {
                    self.offError = "OpenFoodFacts nicht erreichbar"
                    self.isSearchingOFF = false
                }
            }
        }
    }

    func lookupBarcode(_ barcode: String) async throws -> OFFProduct {
        try await offService.lookup(barcode: barcode)
    }

    /// Converts an OFF product into a local `FoodItem` and inserts it into the model context.
    /// Per-serving values are derived from the OFF per-100g values × parsed serving size.
    func createFoodItem(from product: OFFProduct, context: ModelContext) -> FoodItem {
        var servingSize: Double = 100
        var servingUnit: String = "g"
        if let sizeStr = product.servingSize {
            if let num = Double(sizeStr.filter { $0.isNumber || $0 == "." }) {
                servingSize = num
            }
            let units = sizeStr.filter { $0.isLetter }
            if !units.isEmpty { servingUnit = units }
        }

        let item = FoodItem(
            name: product.name,
            caloriesPerServing: (product.caloriesPer100g / 100) * servingSize,
            servingSize: servingSize,
            servingUnit: servingUnit,
            proteinPerServing: product.proteinPer100g.map { ($0 / 100) * servingSize },
            carbsPerServing: product.carbsPer100g.map { ($0 / 100) * servingSize },
            fatPerServing: product.fatPer100g.map { ($0 / 100) * servingSize },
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
