import Foundation

/// Source-tagged projection of a search candidate, carrying every signal the
/// ranker uses. Built from GenericFood / FoodItem / OFFProduct in the ViewModel.
struct RankableCandidate {
    enum Source { case generic, local, off }
    let name: String
    let source: Source
    let isFavorite: Bool
    let isRecent: Bool
    let novaGroup: Int?
    let isGenericCategory: Bool   // fruit/veg/etc.
    let uniqueScansN: Int?
    let completeness: Double?
    var isDACH: Bool = false
}

/// Pure relevance scorer. All weights live here so tuning is one place and the
/// golden-query test locks "generic staple wins" against regressions.
enum FoodSearchRanker {
    private struct NormalizedQuery {
        let normalized: String
        let tokens: [String]
        let matchKey: String
    }

    static func score(query: String, candidate c: RankableCandidate) -> Double {
        let nq = FoodTextNormalizer.normalize(query)
        let q = NormalizedQuery(
            normalized: nq,
            tokens: nq.split(separator: " ").map(String.init),
            matchKey: FoodTextNormalizer.matchKey(fromNormalized: nq)
        )
        return score(query: q, candidate: c)
    }

    private static func score(query q: NormalizedQuery, candidate c: RankableCandidate) -> Double {
        let n = FoodTextNormalizer.normalize(c.name)
        guard !q.normalized.isEmpty, !n.isEmpty else { return 0 }

        let qTokens = q.tokens
        let nTokens = n.split(separator: " ").map(String.init)
        let qLen = Double(q.normalized.count), nLen = Double(n.count)

        // 1. Name match tier.
        var base: Double
        if n == q.normalized || FoodTextNormalizer.matchKey(fromNormalized: n) == q.matchKey {
            base = 1000
        } else if n.hasPrefix(q.normalized) {
            base = 600 + 100 * (qLen / nLen)
        } else if !qTokens.isEmpty && qTokens.allSatisfy({ nTokens.contains($0) }) {
            base = 450
        } else if !qTokens.isEmpty && qTokens.allSatisfy({ qt in nTokens.contains(where: { $0.hasPrefix(qt) }) }) {
            base = 380
        } else if n.contains(q.normalized) {
            base = 300
        } else {
            base = 200 * jaccard(Set(qTokens), Set(nTokens))
        }

        // 2. Tightness: reward short names close to the query length.
        base += 80 * (qLen / nLen)
        // 3. Extra-token penalty: sinks "Bananen chips", "Apfel mus", etc.
        base -= 35 * Double(max(0, nTokens.count - qTokens.count))

        // 4. Source boosts.
        switch c.source {
        case .generic: base += 120
        case .local:   base += 50
        case .off:     break
        }
        if c.isFavorite { base += 180 }
        if c.isRecent   { base += 40 }
        if c.isDACH     { base += 35 }

        // 5. Genericness vs processed.
        if c.novaGroup == 1 { base += 60 }
        if c.isGenericCategory { base += 40 }
        if let nova = c.novaGroup, nova >= 4 { base -= 60 }

        // 6. Popularity tiebreaker (log-damped).
        if let scans = c.uniqueScansN, scans > 0 {
            base += min(50, 15 * log10(1 + Double(scans)))
        }
        // 7. Down-rank near-empty OFF entries.
        if let comp = c.completeness, comp < 0.3 { base -= 40 }

        return base
    }

    /// Sort items by descending score; stable for equal scores (preserves input order).
    static func rank<T>(query: String, items: [T],
                        name: (T) -> String, candidate: (T) -> RankableCandidate) -> [T] {
        let nq = FoodTextNormalizer.normalize(query)
        let q = NormalizedQuery(
            normalized: nq,
            tokens: nq.split(separator: " ").map(String.init),
            matchKey: FoodTextNormalizer.matchKey(fromNormalized: nq)
        )
        return items.enumerated()
            .map { (idx, item) in (idx, item, score(query: q, candidate: candidate(item))) }
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }
            .map { $0.1 }
    }

    private static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty || !b.isEmpty else { return 0 }
        let inter = Double(a.intersection(b).count)
        let union = Double(a.union(b).count)
        return union == 0 ? 0 : inter / union
    }
}
