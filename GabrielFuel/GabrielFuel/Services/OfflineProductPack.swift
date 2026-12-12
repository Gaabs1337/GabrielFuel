import Foundation
import OSLog
import SQLite3

/// Bundled SQLite FTS5 snapshot of 50,000 popular DACH packaged products from
/// Open Food Facts (ODbL, see Settings › Datenquellen).
///
/// Querying a read-only on-disk SQLite database instead of decoding 50,000 JSON
/// rows into RAM on launch gives near-zero startup overhead, minimal memory
/// footprint, O(log N) offline barcode lookups, and ~1 ms FTS5 prefix search.
///
/// Built by `scripts/build_off_sqlite.py` from `OFFProductsDACH.json`.
final class OfflineProductPack: @unchecked Sendable {
    static let shared = OfflineProductPack()
    private static let logger = Logger(subsystem: "com.gabrielfuel.app", category: "OfflinePack")
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let lock = NSLock()
    private var db: OpaquePointer?
    private var cachedCount: Int = 0
    private var openAttempted = false
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    deinit {
        if let db {
            sqlite3_close_v2(db)
        }
    }

    var count: Int {
        lock.withLock {
            ensureOpenLocked()
            return cachedCount
        }
    }

    /// Opens the read-only SQLite database off the main thread once.
    func warmUp() {
        let shouldOpen = lock.withLock { () -> Bool in
            guard !openAttempted else { return false }
            return true
        }
        guard shouldOpen else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            lock.withLock { ensureOpenLocked() }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .gfOfflinePackLoaded, object: nil)
            }
        }
    }

    /// Synchronous open, for tests.
    func loadNow() {
        lock.withLock { ensureOpenLocked() }
    }

    /// Indexed O(log N) barcode lookup, including UPC-A 12↔13 leading-zero variants.
    func lookup(barcode: String) -> OFFProduct? {
        let trimmed = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return lock.withLock {
            ensureOpenLocked()
            guard let db else { return nil }
            if let hit = fetchByCodeLocked(trimmed, db: db) {
                return hit
            }
            // AVFoundation reports 12-digit UPC-A codes as 13-digit EAN-13 with a leading "0".
            if trimmed.count == 13, trimmed.hasPrefix("0") {
                return fetchByCodeLocked(String(trimmed.dropFirst()), db: db)
            }
            if trimmed.count == 12, trimmed.allSatisfy(\.isNumber) {
                return fetchByCodeLocked("0" + trimmed, db: db)
            }
            return nil
        }
    }

    /// Fast FTS5 prefix & multi-token search over German/Austrian-normalized
    /// "brand name", with a substring fallback for German compound words
    /// (e.g. "kuchen" matching "Apfelkuchen"). Final ordering uses `FoodSearchRanker`.
    func search(_ query: String, limit: Int = 30) -> [OFFProduct] {
        let nq = FoodTextNormalizer.normalize(query)
        guard nq.count >= 2 else { return [] }
        let qTokens = nq.split(separator: " ").map(String.init)
        guard !qTokens.isEmpty else { return [] }

        let cap = max(limit * 4, 120)
        let ftsQuery = qTokens.map { "\($0)*" }.joined(separator: " ")

        let candidates: [OFFProduct] = lock.withLock {
            ensureOpenLocked()
            guard let db else { return [] }

            var results: [(id: Int64, product: OFFProduct)] = []
            results.reserveCapacity(cap)

            // 1. Primary FTS5 match: exact & prefix matches first, then by popularity (`id ASC`).
            let ftsSQL = """
                SELECT p.id, p.code, p.name, p.brand, p.kcal, p.protein, p.carbs, p.fat,
                       p.sugar, p.fiber, p.salt, p.serving_amount, p.serving_unit, p.scans
                FROM products_fts f
                JOIN products p ON p.id = f.rowid
                WHERE products_fts MATCH ?1
                ORDER BY CASE
                    WHEN p.normalized = ?2 THEN 0
                    WHEN p.normalized LIKE ?3 THEN 1
                    ELSE 2
                END, p.id ASC
                LIMIT ?4
                """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, ftsSQL, -1, &stmt, nil) == SQLITE_OK, let stmt {
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_text(stmt, 1, ftsQuery, -1, Self.sqliteTransient)
                sqlite3_bind_text(stmt, 2, nq, -1, Self.sqliteTransient)
                sqlite3_bind_text(stmt, 3, "\(nq)%", -1, Self.sqliteTransient)
                sqlite3_bind_int(stmt, 4, Int32(cap))
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let rowId = sqlite3_column_int64(stmt, 0)
                    results.append((rowId, Self.readProduct(from: stmt, startCol: 1)))
                }
            }

            // 2. Substring fallback for German compound words when FTS5 found few prefix hits.
            if results.count < limit {
                let seenIds = Set(results.map(\.id))
                let remaining = cap - results.count
                let likeSQL = """
                    SELECT id, code, name, brand, kcal, protein, carbs, fat,
                           sugar, fiber, salt, serving_amount, serving_unit, scans
                    FROM products
                    WHERE normalized LIKE ?1
                    ORDER BY id ASC
                    LIMIT ?2
                    """
                var likeStmt: OpaquePointer?
                if sqlite3_prepare_v2(db, likeSQL, -1, &likeStmt, nil) == SQLITE_OK, let likeStmt {
                    defer { sqlite3_finalize(likeStmt) }
                    sqlite3_bind_text(likeStmt, 1, "%\(nq)%", -1, Self.sqliteTransient)
                    sqlite3_bind_int(likeStmt, 2, Int32(remaining + seenIds.count))
                    while sqlite3_step(likeStmt) == SQLITE_ROW {
                        let rowId = sqlite3_column_int64(likeStmt, 0)
                        if seenIds.contains(rowId) { continue }
                        results.append((rowId, Self.readProduct(from: likeStmt, startCol: 1)))
                        if results.count >= cap { break }
                    }
                }
            }

            return results.map(\.product)
        }

        guard !candidates.isEmpty else { return [] }
        let ranked = FoodSearchRanker.rank(
            query: query, items: candidates, name: { $0.displayName },
            candidate: { p in
                RankableCandidate(name: p.displayName, source: .off, isFavorite: false, isRecent: false,
                                  novaGroup: nil, isGenericCategory: false,
                                  uniqueScansN: p.uniqueScansN, completeness: nil, isDACH: true)
            }
        )
        return Array(ranked.prefix(limit))
    }

    // MARK: - SQLite internals (called under `lock`)

    private func ensureOpenLocked() {
        guard !openAttempted else { return }
        openAttempted = true
        guard let url = bundle.url(forResource: "OFFProductsDACH", withExtension: "sqlite") else {
            Self.logger.info("No offline SQLite product pack in bundle")
            return
        }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let status = sqlite3_open_v2(url.path, &handle, flags, nil)
        guard status == SQLITE_OK, let handle else {
            if let handle { sqlite3_close_v2(handle) }
            Self.logger.error("Offline SQLite pack failed to open (code \(status))")
            return
        }
        db = handle

        var countStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM products", -1, &countStmt, nil) == SQLITE_OK,
           let countStmt {
            defer { sqlite3_finalize(countStmt) }
            if sqlite3_step(countStmt) == SQLITE_ROW {
                cachedCount = Int(sqlite3_column_int64(countStmt, 0))
            }
        }
    }

    private func fetchByCodeLocked(_ code: String, db: OpaquePointer) -> OFFProduct? {
        let sql = """
            SELECT code, name, brand, kcal, protein, carbs, fat,
                   sugar, fiber, salt, serving_amount, serving_unit, scans
            FROM products
            WHERE code = ?1
            LIMIT 1
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, code, -1, Self.sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return Self.readProduct(from: stmt, startCol: 0)
    }

    private static func readProduct(from stmt: OpaquePointer, startCol c: Int32) -> OFFProduct {
        func text(_ i: Int32) -> String? {
            guard sqlite3_column_type(stmt, i) != SQLITE_NULL,
                  let ptr = sqlite3_column_text(stmt, i) else { return nil }
            return String(cString: ptr)
        }
        func dbl(_ i: Int32) -> Double? {
            guard sqlite3_column_type(stmt, i) != SQLITE_NULL else { return nil }
            return sqlite3_column_double(stmt, i)
        }

        let code = text(c) ?? ""
        let name = text(c + 1) ?? ""
        let brand = text(c + 2)
        let kcal = sqlite3_column_double(stmt, c + 3)
        let servingAmount = dbl(c + 10)
        let servingUnit = text(c + 11) ?? "g"
        let scans = Int(sqlite3_column_int64(stmt, c + 12))

        var p = OFFProduct(
            name: name,
            caloriesPer100g: kcal,
            proteinPer100g: dbl(c + 4),
            carbsPer100g: dbl(c + 5),
            fatPer100g: dbl(c + 6),
            sugarPer100g: dbl(c + 7),
            fiberPer100g: dbl(c + 8),
            saltPer100g: dbl(c + 9),
            servingSize: servingAmount.map { "\(PortionSource.formatQuantity($0)) \(servingUnit)" },
            imageURL: nil,
            barcode: code,
            offId: code,
            countriesTags: ["en:austria", "en:germany"],
            brand: brand
        )
        p.uniqueScansN = scans
        p.isBundled = true
        return p
    }
}

extension Notification.Name {
    static let gfOfflinePackLoaded = Notification.Name("gfOfflinePackLoaded")
}
