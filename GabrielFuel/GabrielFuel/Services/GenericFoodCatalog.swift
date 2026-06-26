import Foundation

/// Loads the bundled generic-food catalog into memory once and answers
/// synchronous prefix/substring searches. Read-only; never mutated at runtime.
final class GenericFoodCatalog {
    static let shared = GenericFoodCatalog()

    let all: [GenericFood]
    /// Parallel array of normalized match material, index-aligned with `all`.
    private let keys: [(matchKey: String, normalizedName: String, tokens: [String])]

    init(bundle: Bundle = .main) {
        let loaded = Self.load(from: bundle)
        all = loaded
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

    private static func load(from bundle: Bundle) -> [GenericFood] {
        guard let url = bundle.url(forResource: "GenericFoods", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let foods = try? JSONDecoder().decode([GenericFood].self, from: data) else {
            assertionFailure("GenericFoods.json missing or undecodable")
            return []
        }
        return foods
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
            // Token clause requires EVERY query token to prefix-match some food
            // token (AND, not OR): otherwise a short token like "m" in "big m"
            // matches every m-word and floods out the relevant hit before the limit.
            if k.normalizedName.contains(nq) || k.matchKey == kq
                || qTokens.allSatisfy({ qt in k.tokens.contains(where: { $0.hasPrefix(qt) }) }) {
                hits.append(all[i])
                if hits.count >= limit { break }
            }
        }
        return hits
    }
}
