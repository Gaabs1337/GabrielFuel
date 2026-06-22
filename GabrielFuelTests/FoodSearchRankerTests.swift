import XCTest
@testable import GabrielFuel

final class FoodSearchRankerTests: XCTestCase {
    private func cand(_ name: String, _ source: RankableCandidate.Source,
                      nova: Int? = nil, generic: Bool = false,
                      scans: Int? = nil, completeness: Double? = nil,
                      favorite: Bool = false) -> RankableCandidate {
        RankableCandidate(name: name, source: source, isFavorite: favorite,
                          isRecent: false, novaGroup: nova, isGenericCategory: generic,
                          uniqueScansN: scans, completeness: completeness)
    }

    /// The generic staple must outscore every branded/processed decoy for each query.
    func test_generic_staple_wins_golden_queries() {
        let cases: [(String, RankableCandidate, [RankableCandidate])] = [
            ("Banane", cand("Banane", .generic, nova: 1, generic: true),
             [cand("Chiquita Banane", .off, nova: 1, scans: 800),
              cand("Bananenchips", .off, nova: 4, scans: 1200),
              cand("Bananenbrot", .off, nova: 3, scans: 200)]),
            ("Apfel", cand("Apfel", .generic, nova: 1, generic: true),
             [cand("Apfelmus", .off, nova: 3, scans: 500),
              cand("Apfelsaft", .off, nova: 4, scans: 900)]),
            ("Ei", cand("Ei", .generic, nova: 1, generic: true),
             [cand("Eiscreme", .off, nova: 4, scans: 600),
              cand("Eier Ravioli", .off, nova: 4, scans: 300)]),
            ("Haferflocken", cand("Haferflocken", .generic, nova: 1, generic: true),
             [cand("Haferflocken Schoko Riegel", .off, nova: 4, scans: 1500)]),
        ]
        for (query, winner, decoys) in cases {
            let ws = FoodSearchRanker.score(query: query, candidate: winner)
            for d in decoys {
                XCTAssertGreaterThan(ws, FoodSearchRanker.score(query: query, candidate: d),
                    "'\(winner.name)' should beat '\(d.name)' for query '\(query)'")
            }
        }
    }

    func test_favorite_local_outranks_unrelated_brand() {
        let fav = cand("Magerquark", .local, generic: false, favorite: true)
        let brand = cand("Quark Dessert Vanille", .off, nova: 4, scans: 2000)
        XCTAssertGreaterThan(FoodSearchRanker.score(query: "Magerquark", candidate: fav),
                             FoodSearchRanker.score(query: "Magerquark", candidate: brand))
    }

    func test_rank_sorts_descending_and_is_stable_for_ties() {
        let items = [cand("Banane", .off), cand("Banane", .generic, nova: 1, generic: true)]
        let ranked = FoodSearchRanker.rank(query: "Banane", items: items, name: { $0.name }, candidate: { $0 })
        XCTAssertEqual(ranked.first?.source, .generic)
    }
}

extension FoodSearchRankerTests {
    func test_merge_dedups_catalog_over_off_by_name() {
        let g = GenericFood(id: "core-banane", name: "Banane", kcal: 89, protein: 1.1, carbs: 20, fat: 0.3,
                            sugar: 12, fiber: 2.6, salt: 0, baseUnit: "g", category: "fruit",
                            defaultServingName: "Stück", defaultServingGrams: 120)
        let offDup = OFFProduct(name: "Banane", caloriesPer100g: 90, proteinPer100g: nil, carbsPer100g: nil,
                                fatPer100g: nil, servingSize: nil, imageURL: nil, barcode: nil, offId: "x")
        let offDistinct = OFFProduct(name: "Bananenchips", caloriesPer100g: 519, proteinPer100g: nil, carbsPer100g: nil,
                                     fatPer100g: nil, servingSize: nil, imageURL: nil, barcode: nil, offId: "y")
        let merged = FoodDatabaseViewModel.mergeRankDedup(
            query: "Banane", generic: [g], local: [], off: [offDup, offDistinct])
        XCTAssertEqual(merged.filter { $0.displayName == "Banane" }.count, 1)
        XCTAssertEqual(merged.first, .generic(g))
        XCTAssertTrue(merged.contains(.off(offDistinct)))
    }
}
