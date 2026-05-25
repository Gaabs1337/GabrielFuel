import Foundation

/// Decoded subset of an OpenFoodFacts product — only the fields GabrielFuel cares about.
struct OFFProduct {
    let name: String
    /// Kilocalories per 100g as returned by the API.
    let caloriesPer100g: Double
    let proteinPer100g: Double?
    let carbsPer100g: Double?
    let fatPer100g: Double?
    /// Raw serving size string from the API (e.g. "30g", "1 biscuit"). May be nil or unparseable.
    let servingSize: String?
    let imageURL: String?
    let barcode: String?
    let offId: String?
}

enum OFFError: Error {
    case notFound
    case networkError(Error)
    case invalidResponse
    case incompleteData
}

/// Client for the OpenFoodFacts public API (no key required).
/// Marked `actor` to serialise the rate-limit throttle across concurrent callers.
/// Max request rate: 10 per minute → enforced via a 6-second minimum interval.
actor OpenFoodFactsService {
    private let baseURL = "https://world.openfoodfacts.org"
    private let userAgent = "GabrielFuel iOS App"
    private var lastRequestTime: Date = .distantPast
    private let minRequestInterval: TimeInterval = 6.0

    private func throttle() async throws {
        let elapsed = Date().timeIntervalSince(lastRequestTime)
        if elapsed < minRequestInterval {
            try await Task.sleep(nanoseconds: UInt64((minRequestInterval - elapsed) * 1_000_000_000))
        }
        lastRequestTime = Date()
    }

    /// Full-text search filtered to DACH products via `countries_tags=de`.
    func search(query: String) async throws -> [OFFProduct] {
        try await throttle()
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlString = "\(baseURL)/cgi/search.pl?search_terms=\(encoded)&search_simple=1&action=process&json=1&page_size=20&countries_tags=de"
        guard let url = URL(string: urlString) else { throw OFFError.invalidResponse }

        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw OFFError.invalidResponse
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let products = json["products"] as? [[String: Any]] else {
            throw OFFError.invalidResponse
        }

        return products.compactMap { parseProduct($0) }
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
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw OFFError.notFound
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = json["status"] as? Int, status == 1,
              let product = json["product"] as? [String: Any] else {
            throw OFFError.notFound
        }

        guard let parsed = parseProduct(product) else {
            throw OFFError.incompleteData
        }
        return parsed
    }

    /// Coerces an OFF nutriment value to Double. Values arrive as JSON numbers
    /// most of the time, but user-contributed products sometimes encode them as
    /// strings ("250" / "12,5"). Plain `as? Double` fails on the string form and
    /// silently drops an otherwise-valid product.
    private func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    /// Maps raw OFF JSON dict to `OFFProduct`. Returns nil if mandatory fields (name, kcal) are missing.
    private func parseProduct(_ dict: [String: Any]) -> OFFProduct? {
        guard let name = dict["product_name"] as? String, !name.isEmpty else { return nil }
        let nutriments = dict["nutriments"] as? [String: Any] ?? [:]
        guard let kcal = doubleValue(nutriments["energy-kcal_100g"]) else { return nil }

        return OFFProduct(
            name: name,
            caloriesPer100g: kcal,
            proteinPer100g: doubleValue(nutriments["proteins_100g"]),
            carbsPer100g: doubleValue(nutriments["carbohydrates_100g"]),
            fatPer100g: doubleValue(nutriments["fat_100g"]),
            servingSize: dict["serving_size"] as? String,
            imageURL: dict["image_front_small_url"] as? String,
            barcode: dict["code"] as? String,
            offId: dict["_id"] as? String
        )
    }
}
