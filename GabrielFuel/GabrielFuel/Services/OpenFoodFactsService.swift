import Foundation

/// Decoded subset of an OpenFoodFacts product — only the fields GabrielFuel cares about.
struct OFFProduct {
    let name: String
    /// Kilocalories per 100g as returned by the API.
    let caloriesPer100g: Double
    let proteinPer100g: Double?
    let carbsPer100g: Double?
    let fatPer100g: Double?
    /// Secondary nutrients (per 100g). All optional — OFF coverage is spotty.
    var sugarPer100g: Double? = nil
    var fiberPer100g: Double? = nil
    var saltPer100g: Double? = nil
    /// Raw serving size string from the API (e.g. "30g", "1 biscuit"). May be nil or unparseable.
    let servingSize: String?
    let imageURL: String?
    let barcode: String?
    let offId: String?
    /// Ranking signals (Search-a-licious). Empty/nil for legacy results.
    var categoriesTags: [String] = []
    var novaGroup: Int? = nil
    var uniqueScansN: Int? = nil
    var completeness: Double? = nil
}

enum OFFError: Error {
    case notFound
    case networkError(Error)
    case invalidResponse
    case incompleteData
    /// HTTP 429 — OFF throttled us; retrying after a pause helps.
    case rateLimited
    /// HTTP 5xx — OFF is down/degraded; the product may well exist.
    case serverUnavailable
}

/// Client for the OpenFoodFacts public API (no key required).
/// Marked `actor` to serialise the rate-limit throttle across concurrent callers.
/// Max request rate: 10 per minute → enforced via a minimum request interval.
actor OpenFoodFactsService {
    /// Process-wide instance. The throttle only limits what shares an instance —
    /// per-ViewModel instances each had their own budget, so the app could
    /// silently exceed OFF's rate limit while individual searches felt slow.
    static let shared = OpenFoodFactsService()

    private let baseURL = "https://world.openfoodfacts.org"
    /// OFF requires "AppName/Version (contact)". The old "GabrielFuel iOS App"
    /// violated the format and risked an IP ban.
    static let userAgentValue = "GabrielFuel/1.0 (gfelb@hotmail.com)"
    /// 1s keeps a single user well under OFF's 10 req/min-per-IP limit.
    /// The ViewModel's debounce + cancel-in-flight is the real rate limiter for
    /// interactive typing; this floor just prevents thundering-herd from bulk calls.
    private let minRequestInterval: TimeInterval = 1.0
    /// Next slot a request may fire at. Reserved BEFORE any await: the previous
    /// `lastRequestTime` bookkeeping updated after sleeping, so two callers
    /// suspended in the same throttle window both woke and fired simultaneously
    /// (actor reentrancy).
    private var nextAllowedRequest: Date = .distantPast
    /// Dedicated session with short timeouts. `URLSession.shared` defaults to 60s
    /// per request — a dead connection froze the scanner's "Suche Produkt…" overlay
    /// for a full minute before failing.
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config)
    }()

    /// Maps a non-200 HTTP status to the matching OFFError. Treating every status
    /// as "not found" told users a product doesn't exist when OFF was merely
    /// rate-limiting (429) or down (5xx).
    private static func error(forStatus status: Int) -> OFFError {
        switch status {
        case 404: return .notFound
        case 429: return .rateLimited
        case 500...599: return .serverUnavailable
        default: return .invalidResponse
        }
    }

    private func throttle() async throws {
        let now = Date()
        let slot = max(now, nextAllowedRequest)
        nextAllowedRequest = slot.addingTimeInterval(minRequestInterval)
        let delay = slot.timeIntervalSince(now)
        if delay > 0 {
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }

    /// Full-text search: tries Search-a-licious first for ranking signals,
    /// falls back to the legacy cgi/search.pl endpoint if it is unavailable.
    func search(query: String) async throws -> [OFFProduct] {
        do {
            return try await searchALicious(query: query)
        } catch {
            // Search-a-licious has no SLA — fall back to the legacy endpoint so
            // search never hard-fails when the new host is degraded.
            return try await searchLegacy(query: query)
        }
    }

    private func searchALicious(query: String) async throws -> [OFFProduct] {
        try await throttle()
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let fields = "product_name,code,nutriments,serving_size,image_front_small_url,categories_tags,nova_group,unique_scans_n,completeness"
        let urlString = "https://search.openfoodfacts.org/search?q=\(encoded)&langs=de&countries_tags=en:germany&sort_by=-popularity_key&page_size=20&fields=\(fields)"
        guard let url = URL(string: urlString) else { throw OFFError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue(Self.userAgentValue, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OFFError.invalidResponse }
        guard http.statusCode == 200 else { throw Self.error(forStatus: http.statusCode) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = json["hits"] as? [[String: Any]] else { throw OFFError.invalidResponse }
        return hits.compactMap { Self.parseProduct($0) }
    }

    /// Legacy full-text search filtered to DACH products via `countries_tags=de`.
    private func searchLegacy(query: String) async throws -> [OFFProduct] {
        try await throttle()
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlString = "\(baseURL)/cgi/search.pl?search_terms=\(encoded)&search_simple=1&action=process&json=1&page_size=20&countries_tags=de"
        guard let url = URL(string: urlString) else { throw OFFError.invalidResponse }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgentValue, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OFFError.invalidResponse }
        guard http.statusCode == 200 else { throw Self.error(forStatus: http.statusCode) }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let products = json["products"] as? [[String: Any]] else {
            throw OFFError.invalidResponse
        }

        return products.compactMap { Self.parseProduct($0) }
    }

    /// Barcode lookup via `/api/v2/product/{barcode}.json`. Returns a single product or throws.
    func lookup(barcode: String) async throws -> OFFProduct {
        try await throttle()
        // Barcodes are usually numeric, but the scanner also accepts symbologies
        // (e.g. Code128) whose payload can contain characters illegal in a URL
        // path — percent-encode so URL(string:) doesn't return nil.
        let encodedBarcode = barcode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? barcode
        let urlString = "\(baseURL)/api/v2/product/\(encodedBarcode).json"
        guard let url = URL(string: urlString) else { throw OFFError.invalidResponse }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgentValue, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OFFError.invalidResponse }
        guard http.statusCode == 200 else { throw Self.error(forStatus: http.statusCode) }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = json["status"] as? Int, status == 1,
              let product = json["product"] as? [String: Any] else {
            throw OFFError.notFound
        }

        guard let parsed = Self.parseProduct(product) else {
            throw OFFError.incompleteData
        }
        return parsed
    }

    /// Coerces an OFF nutriment value to Double. Values arrive as JSON numbers
    /// most of the time, but user-contributed products sometimes encode them as
    /// strings ("250" / "12,5"). Plain `as? Double` fails on the string form and
    /// silently drops an otherwise-valid product.
    static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    /// Energy in kcal/100g. Many user-contributed (esp. EU) products only carry kJ —
    /// requiring `energy-kcal_100g` silently dropped those as "not found". OFF's
    /// plain `energy_100g` is also in kJ.
    static func kcalPer100g(from nutriments: [String: Any]) -> Double? {
        if let kcal = doubleValue(nutriments["energy-kcal_100g"]) { return kcal }
        if let kj = doubleValue(nutriments["energy-kj_100g"]) { return kj / 4.184 }
        if let kj = doubleValue(nutriments["energy_100g"]) { return kj / 4.184 }
        return nil
    }

    /// Maps raw OFF JSON dict to `OFFProduct`. Returns nil if mandatory fields (name, energy) are missing.
    /// Static + internal so parsing stays unit-testable without network access.
    static func parseProduct(_ dict: [String: Any]) -> OFFProduct? {
        guard let name = dict["product_name"] as? String, !name.isEmpty else { return nil }
        let nutriments = dict["nutriments"] as? [String: Any] ?? [:]
        guard let kcal = kcalPer100g(from: nutriments) else { return nil }

        let categories = dict["categories_tags"] as? [String] ?? []
        let nova: Int? = {
            if let n = doubleValue(dict["nova_group"]) { return Int(n) }
            // Legacy endpoint exposes nova_groups_tags like ["1"] or ["en:4-ultra-processed-…"].
            if let tags = dict["nova_groups_tags"] as? [String],
               let first = tags.first,
               let digit = first.first(where: { $0.isNumber }) {
                return Int(String(digit))
            }
            return nil
        }()
        let scans = doubleValue(dict["unique_scans_n"]).map { Int($0) }
        let completeness = doubleValue(dict["completeness"])

        return OFFProduct(
            name: name,
            caloriesPer100g: kcal,
            proteinPer100g: doubleValue(nutriments["proteins_100g"]),
            carbsPer100g: doubleValue(nutriments["carbohydrates_100g"]),
            fatPer100g: doubleValue(nutriments["fat_100g"]),
            sugarPer100g: doubleValue(nutriments["sugars_100g"]),
            fiberPer100g: doubleValue(nutriments["fiber_100g"]),
            saltPer100g: doubleValue(nutriments["salt_100g"]),
            servingSize: dict["serving_size"] as? String,
            imageURL: dict["image_front_small_url"] as? String,
            barcode: dict["code"] as? String,
            offId: dict["_id"] as? String,
            categoriesTags: categories,
            novaGroup: nova,
            uniqueScansN: scans,
            completeness: completeness
        )
    }
}
