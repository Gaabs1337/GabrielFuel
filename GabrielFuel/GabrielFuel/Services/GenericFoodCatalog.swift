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
            // Shortened display names keep their official long name as an
            // alias, so its words stay searchable ("hirtenkaese", "sahnepulver").
            let searchable = ([food.name] + (food.searchAliases ?? [])).joined(separator: " ")
            return (FoodTextNormalizer.matchKey(food.name),
                    FoodTextNormalizer.normalize(searchable),
                    Array(Set(FoodTextNormalizer.tokens(searchable))))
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
        // Typo fallback ("bananne", "joghurd"): only when exact matching came up
        // nearly empty, so correct spellings never pick up fuzzy noise.
        if hits.count < 3, qTokens.contains(where: { $0.count >= 4 }) {
            let already = Set(hits.map(\.id))
            for (i, k) in keys.enumerated() where !already.contains(all[i].id) {
                if qTokens.allSatisfy({ qt in k.tokens.contains(where: { FuzzyMatch.isClose(qt, $0) }) }) {
                    hits.append(all[i])
                }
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

/// Small edit-distance helper for the catalog's typo fallback.
enum FuzzyMatch {
    /// True when `query` is within one edit (two for long words) of `token` or
    /// of a same-length prefix of it, so "joghurd" finds "joghurt" and "bananne"
    /// finds "banane"/"bananenchips". Short words (< 4) never match fuzzily.
    static func isClose(_ query: String, _ token: String) -> Bool {
        guard query.count >= 4, token.count >= 4 else { return query == token }
        let allowed = query.count >= 8 ? 2 : 1
        if abs(token.count - query.count) <= allowed,
           distance(query, token, limit: allowed) <= allowed { return true }
        // Prefix typos: compare against the token's start of similar length.
        if token.count > query.count + allowed {
            let prefix = String(token.prefix(query.count))
            return distance(query, prefix, limit: allowed) <= allowed
        }
        return false
    }

    /// Damerau–Levenshtein (adjacent transpositions) with an early exit once
    /// every cell in a row exceeds `limit`.
    static func distance(_ a: String, _ b: String, limit: Int) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prevPrev = [Int](repeating: 0, count: b.count + 1)
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            var rowMin = cur[0]
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var v = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    v = min(v, prevPrev[j - 2] + 1)
                }
                cur[j] = v
                rowMin = min(rowMin, v)
            }
            if rowMin > limit { return limit + 1 }
            (prevPrev, prev, cur) = (prev, cur, prevPrev)
        }
        return prev[b.count]
    }
}
