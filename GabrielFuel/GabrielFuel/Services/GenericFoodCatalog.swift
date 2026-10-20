import Foundation
import OSLog

/// Loads the bundled generic-food catalog into memory once and answers
/// synchronous prefix/substring searches. Read-only; never mutated at runtime.
final class GenericFoodCatalog {
    static let shared = GenericFoodCatalog()
    private static let logger = Logger(subsystem: "com.gabrielfuel.app", category: "FoodCatalog")

    let all: [GenericFood]
    /// Parallel array of normalized match material, index-aligned with `all`.
    private let keys: [(matchKey: String, normalizedName: String, tokens: [String])]
    private let byBarcode: [String: GenericFood]
    private let byID: [String: GenericFood]

    init(bundle: Bundle = .main) {
        let loaded = Self.load(from: bundle)
        all = loaded
        byID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        byBarcode = loaded.reduce(into: [:]) { index, food in
            if let barcode = food.barcode { index[barcode] = food }
        }
        keys = loaded.map { food in
            (FoodTextNormalizer.matchKey(food.name),
             FoodTextNormalizer.normalize(food.name),
             FoodTextNormalizer.tokens(food.name))
        }
        #if DEBUG
        assert(Set(keys.map(\.matchKey)).count == keys.count,
               "Duplicate match-key in GenericFoods.json — a staple would be silently dropped during merge dedup")
        #endif
    }

    func lookup(barcode: String) -> GenericFood? { byBarcode[barcode] }
    func lookup(id: String) -> GenericFood? { byID[id] }

    private static func load(from bundle: Bundle) -> [GenericFood] {
        guard let url = bundle.url(forResource: "GenericFoods", withExtension: "json") else {
            logger.error("GenericFoods.json is missing from the app bundle")
            return []
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode([GenericFood].self, from: data)
        } catch {
            logger.error("GenericFoods.json could not be loaded: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Case/umlaut-insensitive search. Matches prefix, token, or substring on the
    /// normalized name (final ordering is decided later by FoodSearchRanker).
    func search(_ query: String, limit: Int = 200) -> [GenericFood] {
        let nq = FoodTextNormalizer.normalize(query)
        guard !nq.isEmpty else { return [] }
        let kq = FoodTextNormalizer.matchKey(query)
        let qTokens = FoodTextNormalizer.tokens(query)
        var hits: [GenericFood] = []
        for (i, k) in keys.enumerated() {
            // Candidate text is pre-normalized in `keys`; keep the per-keystroke
            // scan allocation-free even with the expanded Austrian aliases.
            if k.normalizedName.contains(nq) || k.matchKey == kq
                || qTokens.allSatisfy({ qt in k.tokens.contains(where: { $0.hasPrefix(qt) }) }) {
                hits.append(all[i])
            }
        }
        let ranked = FoodSearchRanker.rank(
            query: query,
            items: hits,
            name: { $0.name },
            candidate: { food in
                RankableCandidate(
                    name: food.name,
                    source: .generic,
                    isFavorite: false,
                    isRecent: false,
                    novaGroup: food.novaGroup,
                    isGenericCategory: food.isGenericStaple && food.category != nil,
                    uniqueScansN: nil,
                    completeness: nil
                )
            }
        )
        return Array(ranked.prefix(max(0, limit)))
    }
}
