import Foundation
import OSLog

/// Bundled snapshot of popular DACH packaged products from Open Food Facts
/// (ODbL, see Settings › Datenquellen). Makes branded search instant and
/// offline; live OFF search still runs afterwards and dedups by barcode.
///
/// File: `OFFProductsDACH.json` = `{"rows": [[code, name, brand, kcal,
/// protein, carbs, fat, sugar, fiber, salt, servingAmount, uniqueScans(, "ml")], …]}`,
/// built by `scripts/build_off_pack.py`.
final class OfflineProductPack: @unchecked Sendable {
    static let shared = OfflineProductPack()
    private static let logger = Logger(subsystem: "com.gabrielfuel.app", category: "OfflinePack")

    private struct Entry {
        let product: OFFProduct
        let normalized: String      // brand + name
        let tokens: [String]
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var byBarcode: [String: Int] = [:]
    private var loadStarted = false
    private let bundle: Bundle

    init(bundle: Bundle = .main) { self.bundle = bundle }

    var count: Int { lock.withLock { entries.count } }

    /// Decodes the pack off the main thread once. Searches before it finishes
    /// return nothing; `.gfOfflinePackLoaded` then lets an open search re-run.
    func warmUp() {
        let shouldLoad = lock.withLock { () -> Bool in
            guard !loadStarted else { return false }
            loadStarted = true
            return true
        }
        guard shouldLoad else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            install(Self.load(from: bundle))
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .gfOfflinePackLoaded, object: nil)
            }
        }
    }

    /// Synchronous load, for tests.
    func loadNow() {
        lock.withLock { loadStarted = true }
        install(Self.load(from: bundle))
    }

    private func install(_ loaded: [Entry]) {
        // Rows are sorted by popularity: on a duplicate barcode the first wins.
        let index = Dictionary(loaded.enumerated().compactMap { i, e in e.product.barcode.map { ($0, i) } },
                               uniquingKeysWith: { first, _ in first })
        lock.withLock {
            entries = loaded
            byBarcode = index
        }
    }

    func lookup(barcode: String) -> OFFProduct? {
        lock.withLock { byBarcode[barcode].map { entries[$0].product } }
    }

    /// Same matching rules as the catalog (substring or every query token as a
    /// word prefix) over "brand name"; the most-scanned products come first
    /// and the final order is left to `FoodSearchRanker`.
    func search(_ query: String, limit: Int = 30) -> [OFFProduct] {
        let nq = FoodTextNormalizer.normalize(query)
        guard nq.count >= 2 else { return [] }
        let qTokens = FoodTextNormalizer.tokens(query)
        let snapshot = lock.withLock { entries }
        guard !snapshot.isEmpty else { return [] }
        var hits: [OFFProduct] = []
        for entry in snapshot {
            if entry.normalized.contains(nq)
                || qTokens.allSatisfy({ qt in entry.tokens.contains(where: { $0.hasPrefix(qt) }) }) {
                hits.append(entry.product)
                // Rows are pre-sorted by popularity, so the first hits are the
                // ones worth showing; stop scanning early on broad queries.
                if hits.count >= limit * 4 { break }
            }
        }
        let ranked = FoodSearchRanker.rank(
            query: query, items: hits, name: { $0.displayName },
            candidate: { p in
                RankableCandidate(name: p.displayName, source: .off, isFavorite: false, isRecent: false,
                                  novaGroup: nil, isGenericCategory: false,
                                  uniqueScansN: p.uniqueScansN, completeness: nil, isDACH: true)
            }
        )
        return Array(ranked.prefix(limit))
    }

    private static func load(from bundle: Bundle) -> [Entry] {
        guard let url = bundle.url(forResource: "OFFProductsDACH", withExtension: "json") else {
            logger.info("No offline product pack in bundle")
            return []
        }
        do {
            let data = try Data(contentsOf: url)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = root["rows"] as? [[Any]] else { return [] }
            var out: [Entry] = []
            out.reserveCapacity(rows.count)
            for row in rows {
                guard row.count >= 12,
                      let code = row[0] as? String,
                      let name = row[1] as? String,
                      let kcal = (row[3] as? NSNumber)?.doubleValue else { continue }
                let brand = row[2] as? String
                func num(_ i: Int) -> Double? { (row[i] as? NSNumber)?.doubleValue }
                let servingAmount = num(10)
                // Drinks carry a trailing "ml" so their portion reads "330 ml".
                let servingUnit = row.count > 12 ? (row[12] as? String ?? "g") : "g"
                let product = OFFProduct(
                    name: name,
                    caloriesPer100g: kcal,
                    proteinPer100g: num(4),
                    carbsPer100g: num(5),
                    fatPer100g: num(6),
                    sugarPer100g: num(7),
                    fiberPer100g: num(8),
                    saltPer100g: num(9),
                    servingSize: servingAmount.map { "\(PortionSource.formatQuantity($0)) \(servingUnit)" },
                    imageURL: nil,
                    barcode: code,
                    offId: code,
                    countriesTags: ["en:austria", "en:germany"],
                    brand: brand
                )
                var p = product
                p.uniqueScansN = (row[11] as? NSNumber)?.intValue
                p.isBundled = true
                let text = [brand, name].compactMap { $0 }.joined(separator: " ")
                out.append(Entry(product: p,
                                 normalized: FoodTextNormalizer.normalize(text),
                                 tokens: FoodTextNormalizer.tokens(text)))
            }
            return out
        } catch {
            logger.error("Offline pack failed to load: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }
}

extension Notification.Name {
    static let gfOfflinePackLoaded = Notification.Name("gfOfflinePackLoaded")
}
