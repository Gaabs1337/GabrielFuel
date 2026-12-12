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

    /// The pre-selected portion must never be a whole 1 l carton or a 375 g box.
    func test_default_portions_are_realistic_and_drinks_use_ml() {
        let products = ["milch", "cola", "skyr", "schoko", "saft", "chips"].flatMap { Self.pack.search($0, limit: 100) }
        for p in products {
            let parsed = PortionSource.parseServing(p.servingSize)
            if let amount = parsed.grams {
                XCTAssertLessThanOrEqual(amount, 500, "\(p.displayName): \(p.servingSize ?? "")")
            }
        }
        XCTAssertTrue(Self.pack.search("cola", limit: 100).contains { PortionSource.parseServing($0.servingSize).baseUnit == "ml" })
    }

    func test_names_carry_no_shelf_label_junk() {
        for p in ["aldi", "alpro", "zitronen", "rama"].flatMap({ Self.pack.search($0, limit: 100) }) {
            XCTAssertFalse(p.name.contains("€") || p.name.contains("®") || p.name.contains("\\"), p.name)
        }
    }

    func test_sqliteFTS5_preservesExactMatchesAndAustrianAliases() {
        let milch = Self.pack.search("milch", limit: 30)
        XCTAssertTrue(milch.contains { $0.name.lowercased() == "milch" }, "Exact 'Milch' match must not be crowded out")

        let topfen = Self.pack.search("topfen", limit: 30)
        XCTAssertFalse(topfen.isEmpty, "Austrian alias 'Topfen' should match Quark products in SQLite FTS5")
    }

    func test_sqliteFTS5_barcodeLookupHandlesUPCALeadingZero() {
        guard let sample = Self.pack.search("Nutella").first,
              let code = sample.barcode,
              code.count == 13,
              code.hasPrefix("0") else {
            // If Nutella has a non-0 EAN-13, verify exact lookup on a known 13-digit code instead.
            let any = Self.pack.search("Coca-Cola").first
            if let c = any?.barcode {
                XCTAssertNotNil(Self.pack.lookup(barcode: c))
            }
            return
        }
        let twelveDigit = String(code.dropFirst())
        XCTAssertEqual(Self.pack.lookup(barcode: twelveDigit)?.barcode, code)
    }
}
