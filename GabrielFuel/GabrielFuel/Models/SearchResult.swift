import Foundation

/// One row in the merged results list. Provenance accompanies nutrition values.
enum SearchResult: Identifiable, Equatable {
    case generic(GenericFood)
    case local(FoodItem)
    case off(OFFProduct)

    var id: String {
        switch self {
        case .generic(let g): return "g:\(g.id)"
        case .local(let f):   return "l:\(f.id.uuidString)"
        case .off(let p):     return "o:\(p.offId ?? p.barcode ?? p.name)"
        }
    }

    var displayName: String {
        switch self {
        case .generic(let g): return g.name
        case .local(let f):   return f.name
        case .off(let p):     return p.displayName
        }
    }

    var baseUnit: String {
        switch self {
        case .generic(let g): return g.baseUnit
        case .local(let f):   return f.baseUnit
        case .off(let p):     return PortionSource.parseServing(p.servingSize).baseUnit
        }
    }

    /// Only persisted foods can use the zero-configuration + action. Catalog and
    /// online results first open portion selection and are materialized there.
    var localFoodItem: FoodItem? {
        guard case .local(let item) = self else { return nil }
        return item
    }

    var dataInfo: FoodDataInfo {
        switch self {
        case .generic(let food): return FoodDataInfo(food: food)
        case .local(let item): return FoodDataInfo(item: item)
        case .off(let product): return FoodDataInfo(product: product)
        }
    }

    static func == (a: SearchResult, b: SearchResult) -> Bool { a.id == b.id }
}

/// Display metadata only; it does not change persisted SwiftData nutrition values.
struct FoodDataInfo {
    let label: String
    let detail: String
    let note: String?
    let sourceURL: URL?
    let missingNutrients: String?
    let availableOffline: Bool

    init(food: GenericFood) {
        let status = food.dataStatus ?? (
            food.id.hasPrefix("br-") || food.id.hasPrefix("ff-") ? "unverified" :
                (food.id.hasPrefix("dish-") || food.id.hasPrefix("core-") ? "estimate" : "reference")
        )
        switch status {
        case "verified": label = "Quelle geprüft"
        case "needs_recheck": label = "Prüfung offen"
        case "unverified": label = "Quelle fehlt"
        case "estimate": label = "Schätzwert"
        default: label = "Referenzwert"
        }
        detail = food.sourceName ?? (status == "reference" ? "Bundeslebensmittelschlüssel 4.0" : "Kuratierter Katalog")
        note = food.dataNote ?? (status == "reference" ? "Referenzwert pro 100 g; nicht produktspezifisch." :
            (status == "estimate" ? "Richtwert; konkrete Produkte und Rezepte können abweichen." : nil))
        sourceURL = (food.sourceURL ?? (status == "reference" ? "https://blsdb.de/download" : nil)).flatMap(URL.init(string:))
        missingNutrients = Self.missing(protein: food.protein, carbs: food.carbs, fat: food.fat, sugar: food.sugar, fiber: food.fiber, salt: food.salt)
        availableOffline = true
    }

    init(item: FoodItem) {
        let catalog = item.catalogId.flatMap { GenericFoodCatalog.shared.lookup(id: $0) }
        let original = catalog.map { FoodDataInfo(food: $0) }
        if item.source == .generic, let original {
            let changed = catalog.map {
                item.name != $0.name || item.caloriesPer100 != $0.kcal || item.proteinPer100 != $0.protein
                    || item.carbsPer100 != $0.carbs || item.fatPer100 != $0.fat
                    || item.sugarPer100 != $0.sugar || item.fiberPer100 != $0.fiber
                    || item.saltPer100 != $0.salt
            } ?? false
            label = changed ? "Lokal geändert" : original.label
            detail = "Lokal gespeichert · ursprünglich \(original.detail)"
            note = changed ? "Die aktuellen Nährwerte weichen vom Katalogeintrag ab." : original.note
            sourceURL = original.sourceURL
        } else if item.source == .openFoodFacts {
            label = "Open Food Facts"
            detail = "Lokal gespeichert · ursprünglich Open Food Facts"
            note = "Gespeicherte Werte können nach Bearbeitung vom Original abweichen."
            sourceURL = item.openFoodFactsId.flatMap { URL(string: "https://world.openfoodfacts.org/product/\($0)") }
        } else if item.source == .generic {
            label = "Alter Katalogeintrag"
            detail = "Lokal gespeichert · Quelle nicht mehr im Katalog"
            note = "Für diese Nährwerte ist keine geprüfte Produktquelle hinterlegt."
            sourceURL = nil
        } else {
            label = "Eigener Eintrag"
            detail = "Lokal gespeichert"
            note = nil
            sourceURL = nil
        }
        missingNutrients = Self.missing(protein: item.proteinPer100, carbs: item.carbsPer100, fat: item.fatPer100, sugar: item.sugarPer100, fiber: item.fiberPer100, salt: item.saltPer100)
        availableOffline = true
    }

    init(product: OFFProduct) {
        label = "Open Food Facts"
        detail = product.isBundled ? "Community-Daten · in der App gespeichert" : "Community-Daten · online geladen"
        note = "Einträge können unvollständig oder veraltet sein."
        sourceURL = (product.offId ?? product.barcode).flatMap { URL(string: "https://world.openfoodfacts.org/product/\($0)") }
        missingNutrients = Self.missing(protein: product.proteinPer100g, carbs: product.carbsPer100g, fat: product.fatPer100g, sugar: product.sugarPer100g, fiber: product.fiberPer100g, salt: product.saltPer100g)
        availableOffline = product.isBundled
    }

    private static func missing(protein: Double?, carbs: Double?, fat: Double?, sugar: Double?, fiber: Double?, salt: Double?) -> String? {
        let fields: [(String, Double?)] = [("Eiweiß", protein), ("Kohlenhydrate", carbs), ("Fett", fat), ("Zucker", sugar), ("Ballaststoffe", fiber), ("Salz", salt)]
        let names = fields.compactMap { $0.1 == nil ? $0.0 : nil }
        return names.isEmpty ? nil : "Nicht angegeben: " + names.joined(separator: ", ")
    }
}
