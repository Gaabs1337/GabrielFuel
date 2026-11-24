import XCTest
@testable import GabrielFuel

final class OfflineProductPackTests: XCTestCase {
    private static let pack: OfflineProductPack = {
        let pack = OfflineProductPack()
        pack.loadNow()
        return pack
    }()

    func test_pack_loads_tens_of_thousands_of_products() {
        XCTAssertGreaterThan(Self.pack.count, 30_000)
    }

    func test_search_finds_popular_brands() {
        XCTAssertTrue(Self.pack.search("Nutella").contains { $0.displayName.localizedCaseInsensitiveContains("nutella") })
        XCTAssertTrue(Self.pack.search("milka").contains { $0.displayName.localizedCaseInsensitiveContains("milka") })
        XCTAssertTrue(Self.pack.search("clever").contains { $0.displayName.localizedCaseInsensitiveContains("clever") })
    }

    func test_barcode_lookup_is_offline() {
        let any = Self.pack.search("Nutella").first
        let code = try? XCTUnwrap(any?.barcode)
        XCTAssertNotNil(code.flatMap { Self.pack.lookup(barcode: $0) })
    }

    func test_search_is_fast_enough_per_keystroke() {
        let start = Date()
        for q in ["mi", "milch", "joghurt natur", "prot", "schoko"] { _ = Self.pack.search(q) }
        let perQuery = Date().timeIntervalSince(start) / 5
        print("⏱ offline pack search: \(Int(perQuery * 1000)) ms/query")
        XCTAssertLessThan(perQuery, 0.25)
    }

    func test_rows_have_plausible_nutrition() {
        for p in Self.pack.search("a", limit: 200) {
            XCTAssertGreaterThan(p.caloriesPer100g, 0)
            XCTAssertLessThanOrEqual(p.caloriesPer100g, 900)
        }
    }
}
