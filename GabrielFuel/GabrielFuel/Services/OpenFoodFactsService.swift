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
    /// Country tags let the client prefer DACH products without excluding the
    /// rest of the world (many Austrian products are missing a country tag).
    var countriesTags: [String] = []
    var brand: String? = nil
    /// From the bundled offline pack (OFFProductsDACH.json), not a live request.
    var isBundled = false

    /// Preserve the recognizable brand in search/history when OFF stores it in
    /// a separate field ("Milfina" + "Protein Coffee").
    var displayName: String {
        guard let brand, !brand.isEmpty else { return name }
        let normalizedName = FoodTextNormalizer.normalize(name)
        let normalizedBrand = FoodTextNormalizer.normalize(brand)
        guard !normalizedName.contains(normalizedBrand) else { return name }
        return "\(brand) \(name)"
    }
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
    /// OFF documents 10 search requests/minute and 15 product reads/minute.
    /// Keep separate budgets so a text search never delays a barcode lookup.
    private let minSearchInterval: TimeInterval = 6.0
    private let minProductInterval: TimeInterval = 4.0
    /// Next slots a request may fire at. Reserved BEFORE any await: the previous
    /// `lastRequestTime` bookkeeping updated after sleeping, so two callers
    /// suspended in the same throttle window both woke and fired simultaneously
    /// (actor reentrancy).
    private var nextAllowedSearchRequest: Date = .distantPast
    private var nextAllowedProductRequest: Date = .distantPast
    private var searchCache: [String: (date: Date, products: [OFFProduct])] = [:]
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

    private func throttleSearch() async throws {
        let now = Date()
        let slot = max(now, nextAllowedSearchRequest)
        let reservedNext = slot.addingTimeInterval(minSearchInterval)
        nextAllowedSearchRequest = reservedNext
        let delay = slot.timeIntervalSince(now)
        if delay > 0 {
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                // Refund the reserved slot if this caller was cancelled before sending a request.
                if nextAllowedSearchRequest == reservedNext {
                    nextAllowedSearchRequest = slot
                }
                throw error
            }
        }
    }

    private func throttleProduct() async throws {
        let now = Date()
        let slot = max(now, nextAllowedProductRequest)
        let reservedNext = slot.addingTimeInterval(minProductInterval)
        nextAllowedProductRequest = reservedNext
        let delay = slot.timeIntervalSince(now)
        if delay > 0 {
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                if nextAllowedProductRequest == reservedNext {
                    nextAllowedProductRequest = slot
                }
                throw error
            }
        }
    }

    /// Full-text search: tries Search-a-licious first for ranking signals,
    /// falls back to the legacy cgi/search.pl endpoint if it is unavailable.
    func search(query: String) async throws -> [OFFProduct] {
        let cacheKey = FoodTextNormalizer.normalize(query)
        if let cached = searchCache[cacheKey], Date().timeIntervalSince(cached.date) < 21_600 {
            return cached.products
        }
        let products: [OFFProduct]
        do {
            products = try await searchALicious(query: query)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch let error as OFFError {
            if case .rateLimited = error {
                // A second request to the legacy endpoint would consume the same
                // public search budget and make throttling worse.
                throw error
            }
            guard !Task.isCancelled else { throw CancellationError() }
            products = try await searchLegacy(query: query)
        } catch {
            guard !Task.isCancelled else { throw CancellationError() }
            // Search-a-licious has no SLA — fall back to the legacy endpoint so
            // search never hard-fails when the new host is degraded.
            products = try await searchLegacy(query: query)
        }
        // Bounded cache: evict the oldest entry past 50 distinct queries — a
        // long browsing session otherwise grows the dictionary without limit
        // (~30 products per entry).
        if searchCache.count >= 50,
           let oldest = searchCache.min(by: { $0.value.date < $1.value.date }) {
            searchCache.removeValue(forKey: oldest.key)
        }
        searchCache[cacheKey] = (Date(), products)
        return products
    }

    private func searchALicious(query: String) async throws -> [OFFProduct] {
        try await throttleSearch()
        let fields = "product_name,brands,code,nutriments,serving_size,image_front_small_url,categories_tags,countries_tags,nova_group,unique_scans_n,completeness"
        var components = URLComponents(string: "https://search.openfoodfacts.org/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "langs", value: "de"),
            // Intentionally no country filter: limiting this to Germany made
            // Austrian/Swiss products effectively undiscoverable. DACH hits are
            // preferred later by the ranker, but untagged products stay eligible.
            URLQueryItem(name: "sort_by", value: "-popularity_key"),
            URLQueryItem(name: "page_size", value: "30"),
            URLQueryItem(name: "fields", value: fields)
        ]
        guard let url = components?.url else { throw OFFError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue(Self.userAgentValue, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OFFError.invalidResponse }
        guard http.statusCode == 200 else { throw Self.error(forStatus: http.statusCode) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = json["hits"] as? [[String: Any]] else { throw OFFError.invalidResponse }
        return hits.compactMap { Self.parseProduct($0) }
    }

    /// Legacy world-wide full-text fallback. DACH preference is applied client-side.
    private func searchLegacy(query: String) async throws -> [OFFProduct] {
        try await throttleSearch()
        var components = URLComponents(string: "\(baseURL)/cgi/search.pl")
        components?.queryItems = [
            URLQueryItem(name: "search_terms", value: query),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: "30"),
            URLQueryItem(name: "fields", value: "product_name,brands,code,nutriments,serving_size,image_front_small_url,categories_tags,countries_tags,nova_group,unique_scans_n,completeness")
        ]
        guard let url = components?.url else { throw OFFError.invalidResponse }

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
        try await throttleProduct()
        // Barcodes are usually numeric, but the scanner also accepts symbologies
        // (e.g. Code128) whose payload can contain characters illegal in a URL
        // path — percent-encode so URL(string:) doesn't return nil.
        let encodedBarcode = barcode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? barcode
        let fields = "code,_id,product_name,product_name_de,brands,nutriments,serving_size,categories_tags,nova_group,nova_groups_tags,unique_scans_n,completeness,countries_tags"
        let urlString = "\(baseURL)/api/v2/product/\(encodedBarcode).json?fields=\(fields)"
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
        let rawName = (dict["product_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let deName = (dict["product_name_de"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (rawName?.isEmpty == false ? rawName : nil) ?? (deName?.isEmpty == false ? deName : nil)
        guard let name else { return nil }
        let nutriments = dict["nutriments"] as? [String: Any] ?? [:]
        guard let kcal = kcalPer100g(from: nutriments), kcal.isFinite, kcal >= 0, kcal <= 1000 else { return nil }

        func nonNegativeMacro(_ key: String) -> Double? {
            guard let v = doubleValue(nutriments[key]), v.isFinite, v >= 0, v <= 100 else { return nil }
            return v
        }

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
            proteinPer100g: nonNegativeMacro("proteins_100g"),
            carbsPer100g: nonNegativeMacro("carbohydrates_100g"),
            fatPer100g: nonNegativeMacro("fat_100g"),
            sugarPer100g: nonNegativeMacro("sugars_100g"),
            fiberPer100g: nonNegativeMacro("fiber_100g"),
            saltPer100g: nonNegativeMacro("salt_100g"),
            servingSize: dict["serving_size"] as? String,
            imageURL: dict["image_front_small_url"] as? String,
            barcode: dict["code"] as? String,
            offId: dict["_id"] as? String,
            categoriesTags: categories,
            novaGroup: nova,
            uniqueScansN: scans,
            completeness: completeness,
            countriesTags: dict["countries_tags"] as? [String] ?? [],
            brand: (dict["brands"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
