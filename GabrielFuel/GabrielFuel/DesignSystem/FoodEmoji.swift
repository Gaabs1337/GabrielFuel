import Foundation

/// Maps a food name (and optionally a catalog category) to a food emoji, so
/// diary rows show a recognisable picture instead of a letter.
///
/// Matching is keyword based on the lowercased name. Rules are checked in order,
/// so specific words come before the generic ones they contain
/// ("Süßkartoffel" before "Kartoffel", "Eistee" before "Eis").
/// A keyword starting with "^" only matches at the start of a word, for short
/// words that would otherwise hit inside other words ("^reis" must not match
/// "Preiselbeere", "^ei" must not match "Brei").
enum FoodEmoji {
    static let fallback = "🍽️"

    private static let rules: [(emoji: String, keywords: [String])] = [
        // Drinks first: they contain food words (Eistee, Milchkaffee, Orangensaft).
        ("🍉", ["wassermelone"]),
        ("🥛", ["haferdrink", "sojadrink", "mandeldrink", "reisdrink", "hafermilch", "mandelmilch", "sojamilch"]),
        ("🥤", ["eistee", "^cola", "coca", "coke", "limo", "fanta", "sprite", "energy", "red bull", "spezi"]),
        ("☕", ["kaffee", "espresso", "cappuccino", "^latte", "americano", "flat white", "melange"]),
        ("🍵", ["^tee", "matcha", "kräutertee", "früchtetee"]),
        ("🧃", ["saft", "smoothie"]),
        ("🍺", ["bier", "radler", "weißbier", "weizenbier"]),
        ("🍷", ["^wein", "rotwein", "weißwein", "prosecco", "sekt", "aperol"]),
        ("💧", ["wasser", "mineral"]),
        ("🥛", ["shake", "whey", "proteinpulver"]),

        // Dishes and baked goods (compound names win over their ingredients).
        ("🍕", ["pizza"]),
        ("🍔", ["burger", "big mac", "whopper", "cheeseburger"]),
        ("🌯", ["döner", "dürüm", "wrap", "burrito", "kebab", "falafel"]),
        ("🌮", ["taco", "nachos"]),
        ("🍣", ["sushi", "maki", "nigiri"]),
        ("🍜", ["ramen", "nudelsuppe", "^pho", "udon"]),
        ("🌭", ["hot dog", "hotdog", "würstchen", "bratwurst", "currywurst", "frankfurter", "debreziner", "käsekrainer"]),
        ("🍲", ["suppe", "eintopf", "gulasch", "curry", "chili con", "ragout"]),
        ("🍟", ["pommes", "fries", "wedges"]),
        ("🥗", ["salat", "bowl"]),
        ("🥨", ["brezel", "breze", "laugen"]),
        ("🥐", ["croissant", "kipferl", "gipfeli", "plunder"]),
        ("🍩", ["donut", "krapfen", "berliner"]),
        ("🧁", ["muffin", "cupcake"]),
        ("🍰", ["kuchen", "torte", "cheesecake", "strudel", "tiramisu", "stollen", "lebkuchen"]),
        ("🍪", ["keks", "cookie", "biskuit", "waffel"]),
        ("🥞", ["pfannkuchen", "palatschinke", "pancake", "crêpe", "crepe", "kaiserschmarrn"]),
        ("🍦", ["^eis", "magnum", "gelato", "sorbet", "frozen"]),
        ("🍫", ["schoko", "nutella", "riegel", "praline", "kitkat", "snickers", "twix", "mars"]),
        ("🍬", ["gummi", "bonbon", "haribo", "lakritz", "süßigkeit"]),
        ("🍿", ["popcorn"]),
        ("🍯", ["honig", "marmelade", "konfitüre", "sirup"]),

        // Grains and starches.
        ("🍚", ["milchreis", "^reis", "risotto", "basmati", "jasmin"]),
        ("🍝", ["nudel", "pasta", "spaghetti", "penne", "fusilli", "lasagne", "tortellini", "ravioli", "gnocchi", "spätzle", "makkaroni", "tagliatelle"]),
        ("🥣", ["müsli", "musli", "hafer", "porridge", "granola", "cornflakes", "cerealien", "oats"]),
        ("🌾", ["dinkel", "quinoa", "bulgur", "couscous", "hirse", "grieß", "buchweizen"]),
        ("🥖", ["baguette", "ciabatta", "focaccia"]),
        ("🍞", ["brot", "brötchen", "toast", "semmel", "weckerl", "schrippe", "knäcke", "bagel", "zwieback"]),

        // Nuts and legumes.
        ("🥜", ["erdnuss", "nuss", "nüsse", "mandel", "cashew", "pistazie", "macadamia"]),
        ("🫘", ["bohne", "linse", "kichererbse", "hummus", "edamame", "tofu", "tempeh"]),

        // Vegetables (specific before generic).
        ("🍠", ["süßkartoffel", "suesskartoffel"]),
        ("🥔", ["kartoffel", "erdäpfel", "erdapfel", "püree", "chips", "rösti", "kroketten", "knödel", "knödl"]),
        ("🥒", ["gurke", "zucchini"]),
        ("🥦", ["brokkoli", "broccoli", "blumenkohl", "karfiol"]),
        ("🥕", ["karotte", "möhre", "mohrrübe", "rübli"]),
        ("🍅", ["tomate", "paradeiser"]),
        ("🧅", ["zwiebel", "lauch", "porree"]),
        ("🧄", ["knoblauch"]),
        ("🌽", ["mais"]),
        ("🫑", ["paprika"]),
        ("🍄", ["pilz", "champignon", "schwammerl"]),
        ("🥑", ["avocado", "guacamole"]),
        ("🥬", ["spinat", "kohl", "mangold", "rucola", "pak choi", "grünkohl", "wirsing"]),
        ("🍆", ["aubergine", "melanzani"]),

        // Fruit.
        ("🍎", ["apfel", "äpfel"]),
        ("🍐", ["birne"]),
        ("🍌", ["banane"]),
        ("🍊", ["orange", "mandarine", "clementine", "grapefruit"]),
        ("🍋", ["zitrone", "limette"]),
        ("🍇", ["traube", "rosine"]),
        ("🍓", ["erdbeer", "himbeer"]),
        ("🫐", ["heidelbeer", "blaubeer", "beere"]),
        ("🍒", ["kirsche", "pflaume", "zwetschge", "zwetschke"]),
        ("🍑", ["pfirsich", "nektarine", "aprikose", "marille"]),
        ("🥭", ["mango", "papaya"]),
        ("🍍", ["ananas"]),
        ("🥝", ["kiwi"]),
        ("🍉", ["melone"]),
        ("🥥", ["kokos"]),

        // Fish, meat, eggs, dairy, fats.
        ("🦐", ["garnele", "shrimp", "scampi", "krabbe", "gambas", "krebs", "hummer", "muschel", "tintenfisch", "calamari"]),
        ("🐟", ["fisch", "lachs", "thunfisch", "forelle", "kabeljau", "seelachs", "hering", "makrele", "dorsch", "sardine", "zander", "tilapia", "pangasius"]),
        ("🍗", ["hähnchen", "haehnchen", "huhn", "hühner", "chicken", "pute", "truthahn", "geflügel", "nugget"]),
        ("🥓", ["speck", "bacon", "schinken", "salami", "prosciutto"]),
        ("🥩", ["steak", "rind", "schwein", "schnitzel", "fleisch", "lamm", "kalb", "hack", "faschiert", "braten", "filet", "wurst", "leberkäse"]),
        ("🥚", ["^ei", "omelett", "rührei", "spiegelei"]),
        ("🧀", ["käse", "kaese", "mozzarella", "gouda", "parmesan", "feta", "emmentaler", "cheddar", "camembert", "brie", "halloumi", "ricotta", "mascarpone"]),
        ("🧈", ["rahmbutter"]),  // before "rahm" → milk
        ("🥛", ["milch", "joghurt", "jogurt", "yoghurt", "quark", "topfen", "skyr", "kefir", "pudding", "sahne", "obers", "rahm", "drink"]),
        ("🧈", ["butter", "margarine"]),
        ("🫒", ["olive", "öl"]),
    ]

    private static let categoryEmoji: [String: String] = [
        "fruit": "🍎", "vegetable": "🥦", "grain": "🌾", "bread": "🍞", "cereal": "🥣",
        "pasta": "🍝", "meat": "🥩", "fish": "🐟", "dairy": "🥛", "cheese": "🧀",
        "egg": "🥚", "sweets": "🍬", "drink": "🥤", "legume": "🫘", "nuts": "🥜",
        "spice": "🧂", "fat": "🫒", "sauce": "🥫", "supplement": "💊", "dish": "🍽️",
    ]

    // MARK: - User overrides

    /// UserDefaults key holding `[normalisedName: emoji]` as JSON. Views read it
    /// through `@AppStorage` so a change redraws every thumbnail at once.
    static let overridesKey = "foodEmojiOverrides"

    static func overrideKey(for name: String) -> String {
        name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let cacheLock = NSLock()
    private static var cachedOverridesJSON: String = ""
    private static var cachedOverridesDict: [String: String] = [:]
    private static var cachedMatches: [String: String?] = [:]

    static func decodeOverrides(_ json: String) -> [String: String] {
        guard !json.isEmpty else { return [:] }
        if let hit = cacheLock.withLock({ cachedOverridesJSON == json ? cachedOverridesDict : nil }) {
            return hit
        }
        guard let data = json.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        cacheLock.withLock {
            cachedOverridesJSON = json
            cachedOverridesDict = dict
        }
        return dict
    }

    static func currentOverrides(_ defaults: UserDefaults = .standard) -> [String: String] {
        decodeOverrides(defaults.string(forKey: overridesKey) ?? "")
    }

    /// Saves (or with nil removes) the user's emoji for a food name.
    static func setOverride(_ emoji: String?, for name: String, defaults: UserDefaults = .standard) {
        var dict = currentOverrides(defaults)
        dict[overrideKey(for: name)] = emoji
        let json = (try? JSONEncoder().encode(dict)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        defaults.set(json, forKey: overridesKey)
    }

    /// The user's own pick first, then keyword rules, then the category.
    static func resolve(name: String, category: String? = nil, overrides: [String: String]) -> String? {
        if let own = overrides[overrideKey(for: name)], !own.isEmpty { return own }
        return match(name: name, category: category)
    }

    /// Emoji for a food, or nil when nothing matches (caller decides the fallback).
    static func match(name: String, category: String? = nil) -> String? {
        let cacheKey = "\(name)|\(category ?? "")"
        if let cached = cacheLock.withLock({ cachedMatches[cacheKey] }) {
            return cached
        }
        let lower = name.lowercased()
        let words = lower.split { !$0.isLetter }.map(String.init)
        var resolved: String?
        outer: for rule in rules {
            for keyword in rule.keywords {
                if keyword.hasPrefix("^") {
                    let stem = String(keyword.dropFirst())
                    if words.contains(where: { $0.hasPrefix(stem) }) {
                        resolved = rule.emoji
                        break outer
                    }
                } else if lower.contains(keyword) {
                    resolved = rule.emoji
                    break outer
                }
            }
        }
        if resolved == nil, let category, let emoji = categoryEmoji[category] {
            resolved = emoji
        }
        cacheLock.withLock {
            if cachedMatches.count > 1000 { cachedMatches.removeAll(keepingCapacity: true) }
            cachedMatches[cacheKey] = resolved
        }
        return resolved
    }

    /// Emoji for a food, falling back to a plate.
    static func emoji(for name: String, category: String? = nil) -> String {
        match(name: name, category: category) ?? fallback
    }
}
