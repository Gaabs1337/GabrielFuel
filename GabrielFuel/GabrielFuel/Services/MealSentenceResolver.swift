import Foundation

/// How sure the match is. Anything but `sure` asks the user to look.
enum MealMatchConfidence: Equatable {
    case sure
    /// Right food, but its real portion size is unknown ("ein Big Mac" with
    /// only values per 100 g).
    case guessedAmount
    case unsure
}

/// One understood food, ready to review and log.
struct MealSentenceItem: Identifiable, Equatable {
    /// Stable while the user keeps typing, so edits to a row survive.
    let id: String
    let sourceText: String
    let match: SearchResult?
    var alternatives: [SearchResult] = []
    var confidence: MealMatchConfidence = .sure
    var optionIndex = 0
    var quantity: Double = 0
    var meal: MealType?
    var dayOffset: Int?
    /// Water, tea: understood, nothing to log.
    var isCalorieFree = false

    var isLoggable: Bool { match != nil && quantity > 0 }
}

/// Turns parsed phrases into foods and amounts using only on-device data: the
/// user's own foods, the bundled catalog and the bundled product pack.
@MainActor
final class MealSentenceResolver {
    private struct Match {
        let result: SearchResult
        let everyday: EverydayFood?
        let alternatives: [SearchResult]
        let confidence: MealMatchConfidence
    }

    private let catalog: GenericFoodCatalog
    private let catalogByName: [String: GenericFood]
    private let packSearch: (String) -> [OFFProduct]
    private var localItems: [FoodItem] = []
    private var recentIds: Set<UUID> = []
    /// Amount the user logged last for a food in this meal.
    private var remembered: (FoodItem, MealType?) -> (servings: Double, label: String?)? = { _, _ in nil }
    /// Typing re-resolves the whole sentence; only the phrase being typed is new.
    private var cache: [String: Match?] = [:]

    init(
        catalog: GenericFoodCatalog = .shared,
        packSearch: @escaping (String) -> [OFFProduct] = { OfflineProductPack.shared.search($0, limit: 8) }
    ) {
        self.catalog = catalog
        self.packSearch = packSearch
        catalogByName = Dictionary(catalog.all.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func updateHistory(
        localItems: [FoodItem],
        recentIds: Set<UUID>,
        remembered: @escaping (FoodItem, MealType?) -> (servings: Double, label: String?)?
    ) {
        self.localItems = localItems
        self.recentIds = recentIds
        self.remembered = remembered
        cache = [:]
    }

    // MARK: Sentence → items

    func resolve(_ sentence: String) -> [MealSentenceItem] {
        var items: [MealSentenceItem] = []
        var seen: [String: Int] = [:]
        /// Bread the following toppings go on ("2 Semmeln mit Butter und Honig").
        var base: (count: Double, isBread: Bool, isHotDrink: Bool)?

        func append(_ phrase: MealPhrase, topping: Bool) {
            let baseKey = "\(phrase.meal?.rawValue ?? "")|\(FoodTextNormalizer.normalize(phrase.food))"
            seen[baseKey, default: 0] += 1
            let id = "\(baseKey)#\(seen[baseKey]!)"
            let source = phrase.source.isEmpty ? phrase.food : phrase.source

            if EverydayFoods.isCalorieFree(phrase.food) {
                items.append(MealSentenceItem(id: id, sourceText: source, match: nil, meal: phrase.meal,
                                              dayOffset: phrase.dayOffset, isCalorieFree: true))
                base = topping ? base : (1, false, true)
                return
            }
            guard let match = match(phrase.food) else {
                items.append(MealSentenceItem(id: id, sourceText: source, match: nil, confidence: .unsure,
                                              meal: phrase.meal, dayOffset: phrase.dayOffset))
                if !topping { base = nil }
                return
            }
            let portion = Self.portion(
                for: phrase, match: match.result, everyday: match.everyday,
                base: topping ? base.map { ($0.count, $0.isBread, $0.isHotDrink) } : nil,
                remembered: rememberedAmount(for: match.result, meal: phrase.meal)
            )
            items.append(MealSentenceItem(
                id: id, sourceText: source, match: match.result, alternatives: match.alternatives,
                confidence: match.confidence == .sure && portion.isGuess ? .guessedAmount : match.confidence,
                optionIndex: portion.optionIndex, quantity: portion.quantity,
                meal: phrase.meal, dayOffset: phrase.dayOffset
            ))
            if !topping {
                let counted: Bool
                if case .measure = phrase.unit { counted = false } else { counted = true }
                base = (counted ? max(1, phrase.quantity ?? 1) : 1,
                        Self.isBread(match.result.displayName), Self.isHotDrink(match.result.displayName))
            }
        }

        var previousWasTopping = false
        for phrase in MealSentenceParser.parse(sentence) {
            // "mit Butter und Honig": the honey goes on the bread too. A new
            // amount or a drink ("und ein Kaffee") starts something new.
            let continuesTopping = previousWasTopping && phrase.joinedByAnd && phrase.quantity == nil
                && phrase.unit == nil && EverydayFoods.lookup(phrase.food)?.isSpread == true
            let isTopping = phrase.isTopping || continuesTopping

            let parts = splitAtMit(phrase)
            append(parts[0], topping: isTopping)
            for part in parts.dropFirst() { append(part, topping: true) }
            previousWasTopping = isTopping || parts.count > 1
        }
        return items
    }

    /// "Schnitzel mit Pommes" is one dish in the catalog, "Semmel mit Butter" is
    /// two foods. The catalog decides: keep the phrase whole only on a sure hit.
    private func splitAtMit(_ phrase: MealPhrase) -> [MealPhrase] {
        let words = phrase.food.split(separator: " ").map(String.init)
        guard let index = words.firstIndex(where: { $0.lowercased() == "mit" }), index > 0, index < words.count - 1 else {
            return [phrase]
        }
        // A packaged product merely containing both words is not that dish.
        if let whole = match(phrase.food), whole.confidence == .sure {
            if case .off = whole.result {} else { return [phrase] }
        }
        var head = phrase
        head.food = words[..<index].joined(separator: " ")
        head.source = phrase.source.range(of: " mit ", options: .caseInsensitive).map { String(phrase.source[..<$0.lowerBound]) } ?? ""
        var tail = MealPhrase(food: words[(index + 1)...].joined(separator: " "))
        tail.meal = phrase.meal
        tail.dayOffset = phrase.dayOffset
        tail.isTopping = true
        return [head] + splitAtMit(tail)
    }

    // MARK: Food matching

    private func match(_ food: String) -> Match? {
        let cacheKey = FoodTextNormalizer.normalize(food)
        guard cacheKey.count >= 2 else { return nil }
        if let hit = cache[cacheKey] { return hit }
        // "zwei gekochte Eier", "schwarzer Kaffee": an everyday word stays what it
        // is; other foods only lose the adjective when nothing fits with it.
        let words = food.split(separator: " ").map(String.init)
        let plain = words.filter { !Self.isPreparation($0) }.joined(separator: " ")
        let hasAdjective = !plain.isEmpty && plain.count < food.count
        var found: Match?
        if hasAdjective, EverydayFoods.lookup(food) == nil, EverydayFoods.lookup(plain) != nil {
            found = findMatch(plain)
        } else {
            found = findMatch(food)
            if hasAdjective, found?.confidence != .sure, let simpler = findMatch(plain),
               found == nil || simpler.confidence == .sure {
                found = simpler
            }
        }
        cache[cacheKey] = .some(found)
        return found
    }

    private func findMatch(_ food: String) -> Match? {
        var everyday = EverydayFoods.lookup(food)
        var everydayFood = everyday.flatMap { catalogByName[$0.catalogName] }
        let local = localItems.filter { FoodTextNormalizer.matches(query: food, candidate: $0.name) }
        let generic = catalog.search(food, limit: 40)
        var ranked = FoodDatabaseViewModel.mergeRankDedup(
            query: food, generic: generic, local: local, off: [], recentIds: recentIds
        )
        // Packaged products only when nothing plain fits: "Ritter Sport" yes, "Käse" no.
        var fitting = ranked.first { Self.covers(food, $0.displayName) }
        if everydayFood == nil, fitting == nil {
            ranked = FoodDatabaseViewModel.mergeRankDedup(
                query: food, generic: generic, local: local, off: packSearch(food), recentIds: recentIds
            )
            fitting = ranked.first { Self.covers(food, $0.displayName) }
        }
        var isTypo = false
        if everydayFood == nil, fitting == nil, let near = EverydayFoods.closest(food) {
            everyday = near
            everydayFood = catalogByName[near.catalogName]
            isTypo = true
        }

        var best: SearchResult?
        if let everydayFood {
            best = localItems.first { $0.catalogId == everydayFood.id }.map { .local($0) } ?? .generic(everydayFood)
            // The user's own "Topfen 20 %" beats the generic one, as long as it is
            // really that food: every word matches and the calories are comparable.
            if let own = ranked.first(where: { isOwnVersion($0, of: everydayFood, query: food) }) {
                best = own
            }
        } else {
            best = fitting ?? ranked.first
        }
        guard let best else { return nil }
        let sure = !isTypo && (everydayFood != nil || (fitting != nil && Self.isPlainly(food, best)))
        return Match(
            result: best, everyday: everyday,
            alternatives: Self.alternatives(to: best, in: ranked),
            confidence: sure ? .sure : .unsure
        )
    }

    /// Same kind of food first: beer is swapped for another beer, not for "Bierschinken".
    private static func alternatives(to best: SearchResult, in ranked: [SearchResult]) -> [SearchResult] {
        let others = ranked.filter { $0.id != best.id }
        guard case .generic(let chosen) = best else { return Array(others.prefix(6)) }
        func isOtherKind(_ result: SearchResult) -> Bool {
            if case .generic(let food) = result { return food.category != chosen.category }
            return false
        }
        return Array((others.filter { !isOtherKind($0) } + others.filter(isOtherKind)).prefix(6))
    }

    private func isOwnVersion(_ result: SearchResult, of generic: GenericFood, query: String) -> Bool {
        guard case .local(let item) = result, recentIds.contains(item.id) || item.isFavorite,
              Self.covers(query, item.name) else { return false }
        return item.caloriesPer100 >= generic.kcal * 0.5 && item.caloriesPer100 <= generic.kcal * 2
    }

    /// "Suppe" fits "Miso Suppe", but that is a guess. "Ayran" → "Ayran,
    /// Joghurtgetränk" or a brand in front ("Clever Brokkoli") is not.
    private static func isPlainly(_ query: String, _ result: SearchResult) -> Bool {
        let tokens = FoodTextNormalizer.tokens(query)
        guard tokens.count == 1 else { return true }
        let typed = FoodTextNormalizer.matchKey(fromNormalized: tokens[0])
        let name = FoodTextNormalizer.tokens(result.displayName).filter { Int($0) == nil }
        if name.first?.hasPrefix(typed) == true { return true }
        let isBranded: Bool
        switch result {
        case .generic(let food): isBranded = food.id.hasPrefix("br-") || food.id.hasPrefix("ff-")
        case .local, .off: isBranded = true
        }
        return isBranded && name.last.map(FoodTextNormalizer.matchKey(fromNormalized:)) == typed
    }

    /// Variants the user would have said out loud.
    private static let variants: Set<String> = [
        "sugarfree", "zuckerfrei", "zero", "light", "fettreduziert", "alkoholfrei", "koffeinfrei", "entkoffeiniert",
        "glutenfrei", "vegan", "vegane", "veganer", "veganes", "vegetarisch", "vegetarisches", "pulver", "getrocknet",
    ]

    /// Every typed word appears in the name as a whole word (singular or plural).
    static func covers(_ query: String, _ name: String) -> Bool {
        let named = Set(FoodTextNormalizer.tokens(name))
        guard named.intersection(variants).isSubset(of: FoodTextNormalizer.tokens(query)) else { return false }
        let candidate = Set(named.flatMap { [$0, FoodTextNormalizer.matchKey(fromNormalized: $0)] })
        let tokens = FoodTextNormalizer.tokens(query)
        return !tokens.isEmpty && tokens.allSatisfy {
            candidate.contains($0) || candidate.contains(FoodTextNormalizer.matchKey(fromNormalized: $0))
        }
    }

    private static let preparations = [
        "gekocht", "gebraten", "gegrillt", "geduenstet", "gebacken", "frisch", "warm", "kalt", "heiss", "hart", "weich",
        "schwarz", "selbstgemacht", "hausgemacht", "normal", "natur", "lecker", "gut", "gemischt", "geschnitten",
        "gerieben", "reif", "saftig", "duenn", "dick", "leicht", "ganz", "hartgekocht", "weichgekocht",
    ]
    private static func isPreparation(_ word: String) -> Bool {
        let key = MealSentenceParser.fold(word)
        return preparations.contains { stem in
            key.hasPrefix(stem) && ["", "e", "er", "es", "en", "em"].contains(String(key.dropFirst(stem.count)))
        }
    }

    // MARK: Amounts

    private func rememberedAmount(for result: SearchResult, meal: MealType?) -> (servings: Double, label: String?)? {
        guard case .local(let item) = result else { return nil }
        return remembered(item, meal)
    }

    static func isBread(_ name: String) -> Bool {
        let n = FoodTextNormalizer.normalize(name)
        return ["brot", "broetchen", "toast", "brezel", "croissant", "baguette", "ciabatta", "zwieback", "bagel"]
            .contains(where: n.contains) && !n.contains("aufstrich")
    }
    static func isHotDrink(_ name: String) -> Bool {
        let n = FoodTextNormalizer.normalize(name)
        return ["kaffee getraenk", "espresso", "cappuccino", "tee getraenk"].contains(where: n.hasPrefix)
    }

    static func portion(
        for phrase: MealPhrase,
        match: SearchResult,
        everyday: EverydayFood?,
        base: (count: Double, isBread: Bool, isHotDrink: Bool)?,
        remembered: (servings: Double, label: String?)?
    ) -> (optionIndex: Int, quantity: Double, isGuess: Bool) {
        let source = match.portionSource
        let standard = source.option(at: source.defaultServingIndex)
        func grams(_ value: Double, isGuess: Bool = false) -> (Int, Double, Bool) {
            (source.baseOptionIndex, value < 10 ? (value * 10).rounded() / 10 : value.rounded(), isGuess)
        }
        /// `count` default servings, or of the everyday portion where the catalog's is off.
        func servings(_ count: Double) -> (Int, Double, Bool) {
            if let portion = everyday?.portion { return grams(portion * count) }
            // Some community rows claim a "serving" of 1 g.
            if case .off = match, standard.gramEquivalent < 5 { return grams(100 * count, isGuess: true) }
            if standard.isBaseUnit { return grams(100 * count, isGuess: true) }
            return (source.defaultServingIndex, count, standard.name.contains("100"))
        }

        // Exact weights win over everything.
        if case .measure(let perUnit) = phrase.unit {
            return grams((phrase.quantity ?? 1) * perUnit)
        }
        let count = (phrase.quantity ?? 1) * phrase.size

        if case .household(let label, let fallback) = phrase.unit {
            if let index = source.servingOptions.firstIndex(where: {
                FoodTextNormalizer.normalize($0.name) == FoodTextNormalizer.normalize(label)
            }) { return (index, count, false) }
            if fallback == 0 { return servings(count) }   // "Portion"
            if label == "Scheibe", isBread(match.displayName) { return grams(45 * count) }
            // A tin of fish is not a tin of cola.
            if label == "Dose", source.baseUnit == "g", standard.name != "Glas" { return grams(150 * count) }
            return grams(fallback * count)
        }
        if phrase.unit == .piece {
            if let piece = everyday?.piece { return grams(piece * count) }
            // "ein Stück Pizza" is a slice, "eine Pizza" the whole thing.
            if FoodTextNormalizer.normalize(match.displayName).hasPrefix("pizza") { return grams(100 * count, isGuess: true) }
            return servings(count)
        }

        guard let quantity = phrase.quantity else {
            if let base {
                let name = FoodTextNormalizer.normalize(match.displayName)
                if base.isHotDrink, name.contains("milch") || name.contains("drink") { return grams(30 * phrase.size) }
                if base.isBread, everyday?.isSpread == true { return servings(base.count * phrase.size) }
                return servings(phrase.size)
            }
            if let remembered {
                let last = source.selection(forLastServings: remembered.servings, label: remembered.label)
                return (last.optionIndex, last.quantity * phrase.size, false)
            }
            return servings(phrase.size)
        }

        // A bare number. Small foods are counted ("30 Gummibärchen"), for the
        // rest a large number can only be grams ("200 Topfen").
        if quantity >= 20, (everyday?.piece ?? 100) > 15 { return grams(quantity) }
        if let piece = everyday?.piece, !(phrase.isArticle && everyday?.portion != nil) { return grams(piece * count) }
        return servings(count)
    }

}

extension SearchResult {
    /// Portion model for any result without writing to the database.
    var portionSource: PortionSource {
        switch self {
        case .local(let item): return PortionSource(foodItem: item)
        case .off(let product): return PortionSource(offProduct: product)
        case .generic(let food):
            var options = [ServingOption(name: food.baseUnit, gramEquivalent: 1)]
            if let name = food.defaultServingName, let grams = food.defaultServingGrams, grams > 0 {
                options.append(ServingOption(name: name, gramEquivalent: grams))
            }
            return PortionSource(
                displayName: food.name, caloriesPer100: food.kcal, proteinPer100: food.protein,
                carbsPer100: food.carbs, fatPer100: food.fat, sugarPer100: food.sugar,
                fiberPer100: food.fiber, saltPer100: food.salt, baseUnit: food.baseUnit,
                servingOptions: options, defaultServingIndex: options.count - 1
            )
        }
    }
}

extension PortionSource {
    var baseOptionIndex: Int { servingOptions.firstIndex(where: \.isBaseUnit) ?? 0 }
}
