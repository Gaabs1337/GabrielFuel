import Foundation

/// One food mention cut out of a free-form sentence, before any database lookup.
struct MealPhrase: Equatable {
    /// Food words exactly as typed ("Semmeln", "Schnitzel mit Pommes").
    var food: String
    /// The food with its amount, as typed ("3 Kartoffeln"), for showing back.
    var source = ""
    /// nil when the user named no amount. An article ("ein Kaffee") counts as 1.
    var quantity: Double?
    /// The amount came from "ein/eine", not from a real number.
    var isArticle = false
    var unit: MealUnit?
    /// "groß" 1.5, "klein" 0.75, "etwas" 0.5. Never applied to weights.
    var size: Double = 1
    var meal: MealType?
    /// -1 for "gestern", -2 for "vorgestern", nil when no day was named.
    var dayOffset: Int?
    /// Follows a "mit" ("… mit einem Löffel Honig"), so it goes onto or into the
    /// previous food.
    var isTopping = false
    /// Joined to the previous phrase by "und" rather than a comma.
    var joinedByAnd = false
}

enum MealUnit: Equatable {
    /// Absolute amount: grams or millilitres per unit.
    case measure(Double)
    /// Household unit with its canonical serving name and a fallback weight.
    case household(String, Double)
    case piece
}

/// Splits German everyday sentences into food phrases. Pure text work: no
/// catalog, no network, no clock, so every rule is unit-testable.
enum MealSentenceParser {
    // MARK: Vocabulary (folded: lowercase, ä→ae, ß→ss)

    private static let numbers: [String: Double] = [
        "null": 0, "eins": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4, "fuenf": 5, "sechs": 6,
        "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwoelf": 12,
        "eineinhalb": 1.5, "einenhalb": 1.5, "anderthalb": 1.5, "zweieinhalb": 2.5, "dreieinhalb": 3.5,
        "dreiviertel": 0.75, "viertel": 0.25, "paar": 3,
    ]
    private static let articles: Set<String> = ["ein", "eine", "einen", "einem", "einer", "eines", "a", "an", "ne", "nen"]
    private static let halves: Set<String> = ["halb", "halbe", "halber", "halbes", "halben", "halbem"]

    private static let sizes: [(stem: String, factor: Double)] = [
        ("riesig", 2), ("riesen", 2), ("gross", 1.5), ("klein", 0.75), ("mittler", 1), ("mittelgross", 1),
        ("doppelt", 2),
    ]
    private static let vague: [String: Double] = [
        "bisschen": 0.5, "bissl": 0.5, "bisserl": 0.5, "etwas": 0.5, "wenig": 0.5, "viel": 1.5,
    ]

    private static let units: [String: MealUnit] = {
        var map: [String: MealUnit] = [:]
        func add(_ unit: MealUnit, _ words: String...) { words.forEach { map[$0] = unit } }
        add(.measure(1), "g", "gr", "gramm", "ml", "milliliter")
        add(.measure(10), "dag", "deka", "cl", "zentiliter")
        add(.measure(100), "dl", "deziliter")
        add(.measure(500), "pfund", "kruegerl", "mass")
        add(.measure(1000), "kg", "kilo", "kilogramm", "l", "liter")
        add(.measure(330), "seidl", "seiterl")
        add(.measure(125), "achterl")
        add(.measure(250), "vierterl", "viertele")
        add(.household("EL", 12), "el", "essloeffel", "loeffel", "suppenloeffel")
        add(.household("TL", 5), "tl", "teeloeffel", "kaffeeloeffel")
        add(.household("Tasse", 200), "tasse", "tassen", "haeferl", "becherl")
        add(.household("Glas", 200), "glas", "glaeser", "glaserl")
        add(.household("Becher", 200), "becher")
        add(.household("Scheibe", 30), "scheibe", "scheiben", "scheiberl", "blatt", "blaetter")
        add(.household("Handvoll", 30), "handvoll", "hand")
        add(.household("Dose", 330), "dose", "dosen")
        add(.household("Flasche", 500), "flasche", "flaschen", "flascherl")
        add(.household("Teller", 350), "teller")
        add(.household("Schale", 250), "schale", "schalen", "schuessel", "schuesseln", "schuesserl", "bowl")
        add(.household("Portion", 0), "portion", "portionen")
        add(.household("Riegel", 25), "riegel", "rippe", "rippen")
        add(.household("Kugel", 50), "kugel", "kugeln")
        add(.household("Scoop", 30), "scoop", "scoops", "messloeffel")
        add(.household("Prise", 1), "prise", "prisen")
        add(.household("Schuss", 30), "schuss")
        add(.household("Packung", 200), "packung", "packungen", "packerl", "pkg", "beutel", "sackerl")
        add(.piece, "stueck", "stuecke", "stk", "stueckchen", "stuecker")
        return map
    }()

    private static let meals: [String: MealType] = {
        var map: [String: MealType] = [:]
        func add(_ meal: MealType, _ words: String...) { words.forEach { map[$0] = meal } }
        add(.breakfast, "fruehstueck", "fruehstuecks", "morgens", "frueh", "vormittag", "vormittags")
        add(.lunch, "mittag", "mittags", "mittagessen")
        add(.dinner, "abend", "abends", "abendessen", "abendbrot", "nachtmahl", "nachtessen")
        add(.snack, "snack", "snacks", "jause", "nachmittag", "nachmittags", "zwischendurch")
        return map
    }()
    private static let days: [String: Int] = ["gestern": -1, "vorgestern": -2]

    private static let conjunctions: Set<String> = [
        "und", "dazu", "plus", "sowie", "danach", "dann", "anschliessend", "ausserdem", "nachher", "spaeter", "u",
    ]
    /// Dropped wherever they appear.
    private static let noise: Set<String> = [
        "ich", "wir", "hab", "habe", "haben", "hatte", "hatten", "gegessen", "getrunken", "gehabt", "gegoennt",
        "gab", "gabs", "es", "mir", "uns", "noch", "auch", "heute", "nur", "bitte", "logge", "war", "waren",
        "gehaeuft", "gehaeufte", "gehaeufter", "gestrichen", "gestrichene", "gestrichener", "mal", "voll", "nichts",
    ]
    /// Dropped only at the edges of a food, so "Thunfisch in Öl" survives.
    private static let edgeFillers: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "am", "zum", "zu", "zur", "im", "in", "um", "so", "ca", "circa",
        "etwa", "ungefaehr", "von", "vom", "als", "mit", "meine", "meinen", "mein", "aus", "auf", "fuer",
    ]
    private static let negations: Set<String> = ["ohne", "kein", "keine", "keinen", "keiner"]

    static func fold(_ word: String) -> String {
        word.lowercased()
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
    }

    // MARK: Tokenizing

    static func tokenize(_ sentence: String) -> [String] {
        var s = sentence.precomposedStringWithCanonicalMapping
        func sub(_ pattern: String, _ replacement: String) {
            s = s.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
        }
        // Clock times say nothing about food.
        sub(#"\b(um|gegen)\s+\d{1,2}([:.]\d{2})?(\s*uhr)?\b(?!\s*(g|ml|x)\b)"#, " ")
        sub(#"\b\d{1,2}([:.]\d{2})?\s*uhr\b"#, " ")
        for (glyph, value) in [("½", ".5"), ("¼", ".25"), ("¾", ".75")] {
            sub(#"(\d)\s?\#(glyph)"#, "$1\(value)")
            s = s.replacingOccurrences(of: glyph, with: " 0\(value) ")
        }
        sub(#"\b(\d)\s+1/2\b"#, "$1.5")
        sub(#"\b1/2\b"#, "0.5")
        sub(#"\b1/4\b"#, "0.25")
        sub(#"\b3/4\b"#, "0.75")
        sub(#"(\d),(\d)"#, "$1.$2")
        sub(#"(\d)\s+%"#, "$1%")
        sub(#"\b(\d+)\s*[x×]\s*"#, "$1 ")
        sub(#"\s[x×]\s?(\d+)\b"#, " $1")
        sub(#"(\d)([a-zäöü])"#, "$1 $2")
        sub(#"[\n;•+&]|\.(?=\s|$)|!|\?"#, " , ")
        sub(#",(?!\d)"#, " , ")
        sub(#"[:()"„“”]"#, " ")
        return s.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// True when a search text reads like a described meal ("2 Eier und Toast")
    /// rather than the name of one food.
    static func looksLikeMeal(_ text: String) -> Bool {
        let phrases = parse(text)
        return phrases.count > 1 || phrases.contains { $0.unit != nil || ($0.quantity != nil && !$0.isArticle) }
    }

    // MARK: Parsing

    static func parse(_ sentence: String) -> [MealPhrase] {
        let tokens = tokenize(sentence)
        let keys = tokens.map(fold)

        var phrases: [MealPhrase] = []
        var current = MealPhrase(food: "")
        var words: [String] = []
        var typed: [String] = []
        var meal: MealType?
        var day: Int?
        /// First phrase a trailing "… zum Frühstück" still applies to.
        var runStart = 0
        var skipping = false
        /// The food already has its amount behind it, so the next word is new.
        var closed = false
        var nextJoinedByAnd = false

        /// "Haferflocken 50 g Milch 200 ml" puts weights behind the food,
        /// "Banane 200 g Topfen" in front. A weight with nothing or another
        /// number after it settles it for that part of the sentence.
        func weightsFollowFood(at index: Int) -> Bool {
            var start = index, end = index
            while start > 0, !isBreak(start - 1) { start -= 1 }
            while !isBreak(end) { end += 1 }
            return (start..<end).contains { j in
                guard number(j) != nil, j + 1 < end, case .measure = units[keys[j + 1]] else { return false }
                return j + 2 >= end || number(j + 2) != nil
            }
        }
        func isBreak(_ index: Int) -> Bool {
            index >= keys.count || keys[index] == "," || conjunctions.contains(keys[index])
        }
        func number(_ index: Int) -> Double? {
            guard index < keys.count, !keys[index].contains("%") else { return nil }
            return numbers[keys[index]] ?? Double(keys[index])
        }
        func isSize(_ key: String) -> Double? {
            sizes.first { stem, _ in
                key.hasPrefix(stem) && ["", "e", "er", "es", "en", "em"].contains(String(key.dropFirst(stem.count)))
            }?.factor
        }
        func startsAmount(_ index: Int) -> Bool {
            guard index < keys.count else { return false }
            let key = keys[index]
            return number(index) != nil || articles.contains(key) || halves.contains(key)
                || vague[key] != nil || units[key] != nil || isSize(key) != nil
        }
        func flush(joinedByAnd: Bool = false, thenTopping: Bool = false) {
            while let last = words.last, edgeFillers.contains(fold(last)) { words.removeLast() }
            if !words.isEmpty {
                current.food = words.joined(separator: " ")
                while let last = typed.last, edgeFillers.contains(fold(last)) { typed.removeLast() }
                current.source = typed.joined(separator: " ")
                    .replacingOccurrences(of: #"\b0\.5(?= )"#, with: "½", options: .regularExpression)
                    .replacingOccurrences(of: #"(\d)\.(\d)"#, with: "$1,$2", options: .regularExpression)
                current.meal = meal
                current.dayOffset = day
                current.joinedByAnd = nextJoinedByAnd
                phrases.append(current)
                nextJoinedByAnd = false
            }
            nextJoinedByAnd = joinedByAnd
            words = []
            typed = []
            current = MealPhrase(food: "")
            current.isTopping = thenTopping
            skipping = false
            closed = false
        }
        func multiply(_ factor: Double) { current.quantity = (current.quantity ?? 1) * factor; current.isArticle = false }

        var i = 0
        while i < tokens.count {
            let key = keys[i]
            defer { i += 1 }

            if key == "," { flush(); continue }
            if conjunctions.contains(key) { flush(joinedByAnd: key == "und" || key == "u"); continue }

            if let named = meals[key] {
                if !words.isEmpty, isBreak(i + 1) {
                    // "2 Eier und Brot zum Frühstück": label everything so far.
                    flush()
                    for p in runStart..<phrases.count { phrases[p].meal = named }
                    meal = nil
                } else {
                    flush()
                    meal = named
                }
                runStart = phrases.count
                continue
            }
            if let offset = days[key] {
                if day == nil, !phrases.isEmpty || !words.isEmpty {
                    for p in phrases.indices where phrases[p].dayOffset == nil { phrases[p].dayOffset = offset }
                }
                day = offset
                continue
            }
            if negations.contains(key) { skipping = true; continue }
            // "Eierspeis aus 3 Eiern" describes the dish, it is not a second food.
            if key == "aus", !words.isEmpty, startsAmount(i + 1) { skipping = true; continue }
            if skipping, key == "mit" { skipping = false }
            if skipping || noise.contains(key) { continue }

            if key == "mit" {
                guard !words.isEmpty else { continue }
                if startsAmount(i + 1) { flush(thenTopping: true) } else { words.append(tokens[i]); typed.append(tokens[i]) }
                continue
            }

            if words.isEmpty {
                if edgeFillers.contains(key) { continue }
                typed.append(tokens[i])
                if halves.contains(key) {
                    // "eine Halbe Bier" is half a litre, "eine halbe Avocado" is half a piece.
                    if i + 1 < keys.count, keys[i + 1].hasSuffix("bier") || keys[i + 1] == "radler" {
                        current.unit = .measure(500)
                    } else { multiply(0.5) }
                    continue
                }
                if articles.contains(key) {
                    if current.quantity == nil { current.quantity = 1; current.isArticle = true }
                    continue
                }
                if let value = number(i) {
                    if current.quantity == nil || current.isArticle { current.quantity = value } else { multiply(value) }
                    // "ein Paar Würstel" is two, "ein paar Nüsse" is a few.
                    if tokens[i] == "Paar" { current.quantity = 2 }
                    current.isArticle = false
                    continue
                }
                if let factor = vague[key] {
                    current.size *= factor
                    if current.isArticle { current.quantity = nil; current.isArticle = false }
                    continue
                }
                if let factor = isSize(key) { current.size *= factor; continue }
                // A lone unit word is the food itself ("ein Riegel").
                if current.unit == nil, let unit = units[key], !isBreak(i + 1) { current.unit = unit; continue }
                words.append(tokens[i])
                continue
            }

            // An amount after the food: "Topfen 250 g" belongs to it, "Eier 200 g Topfen" starts the next one.
            if let value = number(i) {
                let unit = i + 1 < keys.count ? units[keys[i + 1]] : nil
                let end = unit == nil ? i + 1 : i + 2
                var trails = isBreak(end) || meals[keys[end]] != nil || keys[end] == "mit"
                if case .measure = unit, weightsFollowFood(at: i) { trails = true }
                if trails, current.quantity == nil || current.isArticle {
                    typed += tokens[i..<min(end, tokens.count)]
                    current.quantity = value
                    current.isArticle = false
                    current.unit = unit ?? current.unit
                    if unit != nil { i += 1 }
                    closed = true
                } else {
                    flush()
                    i -= 1   // read the number again as the start of the next food
                }
                continue
            }
            if articles.contains(key) || closed { flush(); i -= 1; continue }
            words.append(tokens[i])
            typed.append(tokens[i])
        }
        flush()
        return phrases
    }
}
