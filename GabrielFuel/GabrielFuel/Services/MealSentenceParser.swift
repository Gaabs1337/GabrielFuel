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
    /// -1 for "gestern", -7…-1 for a weekday, nil for today or no day at all.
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
    /// "500 kcal Pizza": the amount that has this much energy. Holds the kcal in
    /// one unit, since people also say kJ.
    case energy(Double)

    var isEnergy: Bool { if case .energy = self { true } else { false } }
}

/// Splits German everyday sentences into food phrases. Pure text work: no
/// catalog, no network, and today's weekday is passed in, so every rule is
/// unit-testable.
enum MealSentenceParser {
    // MARK: Vocabulary (folded: lowercase, ä→ae, ß→ss)

    private static let numbers: [String: Double] = [
        "null": 0, "eins": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4, "fuenf": 5, "sechs": 6,
        "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwoelf": 12,
        "eineinhalb": 1.5, "einenhalb": 1.5, "anderthalb": 1.5, "zweieinhalb": 2.5, "dreieinhalb": 3.5,
        "dreiviertel": 0.75, "viertel": 0.25, "drittel": 1.0 / 3, "achtel": 0.125, "paar": 3,
    ]
    private static let teensAndTens: [String: Double] = [
        "dreizehn": 13, "vierzehn": 14, "fuenfzehn": 15, "sechzehn": 16, "siebzehn": 17, "achtzehn": 18, "neunzehn": 19,
        "zwanzig": 20, "dreissig": 30, "vierzig": 40, "fuenfzig": 50, "sechzig": 60, "siebzig": 70, "achtzig": 80,
        "neunzig": 90,
    ]
    private static let digits: [String: Double] = [
        "ein": 1, "zwei": 2, "drei": 3, "vier": 4, "fuenf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9,
    ]

    /// Siri writes out what it hears: "zwanzig", "fünfundzwanzig", "zweihundertfünfzig".
    static func numberWord(_ word: String) -> Double? {
        if let value = numbers[word] ?? teensAndTens[word] { return value }
        if word == "tausend" || word == "eintausend" { return 1000 }
        if let hundred = word.range(of: "hundert") {
            let prefix = String(word[..<hundred.lowerBound])
            guard let hundreds = prefix.isEmpty ? 1 : digits[prefix] else { return nil }
            var rest = String(word[hundred.upperBound...])
            if rest.hasPrefix("und") { rest.removeFirst(3) }
            if rest.isEmpty { return hundreds * 100 }
            guard let small = rest == "eins" ? 1 : numberWord(rest), small >= 1, small < 100, small == small.rounded() else { return nil }
            return hundreds * 100 + small
        }
        if let and = word.range(of: "und"), let one = digits[String(word[..<and.lowerBound])],
           let ten = teensAndTens[String(word[and.upperBound...])], ten >= 20 { return ten + one }
        return nil
    }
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
        add(.household("Riegel", 25), "riegel", "rippe", "rippen", "reihe", "reihen")
        add(.household("Tafel", 100), "tafel", "tafeln")
        add(.household("Kugel", 50), "kugel", "kugeln")
        add(.household("Scoop", 30), "scoop", "scoops", "messloeffel")
        add(.household("Prise", 1), "prise", "prisen")
        add(.household("Schuss", 30), "schuss")
        add(.household("Packung", 200), "packung", "packungen", "packerl", "pkg", "beutel", "sackerl")
        add(.energy(1), "kcal", "kalorien", "kilokalorien")
        add(.energy(1 / 4.184), "kj", "kilojoule")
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
    private static let days: [String: Int] = ["heute": 0, "gestern": -1, "vorgestern": -2]
    /// Calendar weekday numbers (Sunday is 1).
    private static let weekdays: [String: Int] = [
        "sonntag": 1, "montag": 2, "dienstag": 3, "mittwoch": 4, "donnerstag": 5, "freitag": 6, "samstag": 7, "sonnabend": 7,
    ]
    private static let lastWords: Set<String> = ["letzten", "letzter", "vorigen", "vergangenen"]

    private static let conjunctions: Set<String> = [
        "und", "dazu", "plus", "sowie", "danach", "dann", "anschliessend", "ausserdem", "nachher", "spaeter", "u",
    ]
    /// Dropped wherever they appear.
    private static let noise: Set<String> = [
        "ich", "wir", "hab", "habe", "haben", "hatte", "hatten", "gegessen", "getrunken", "gehabt", "gegoennt",
        "gab", "gabs", "es", "mir", "uns", "noch", "auch", "nur", "bitte", "logge", "war", "waren",
        "gehaeuft", "gehaeufte", "gehaeufter", "gestrichen", "gestrichene", "gestrichener", "mal", "voll", "nichts",
        "esse", "ess", "ass", "trinke", "trank", "vorhin", "eben", "gerade", "grad", "jetzt", "schon",
    ]
    /// Dropped only at the edges of a food, so "Thunfisch in Öl" survives.
    private static let edgeFillers: Set<String> = [
        "der", "die", "das", "den", "dem", "des", "am", "zum", "zu", "zur", "im", "in", "um", "so", "ca", "circa",
        "etwa", "ungefaehr", "von", "vom", "als", "mit", "meine", "meinen", "mein", "aus", "auf", "fuer",
    ]
    private static let negations: Set<String> = ["ohne", "kein", "keine", "keinen", "keiner", "weder"]
    /// What people leave out by the pair: "ohne Milch und Zucker".
    private static let condiments: Set<String> = [
        "milch", "zucker", "sahne", "obers", "schlagobers", "salz", "pfeffer", "butter", "sauce", "sosse", "ketchup",
        "mayo", "mayonnaise", "majo", "senf", "zwiebel", "zwiebeln", "kaese", "honig", "suessstoff", "dressing", "oel",
        "eis",
    ]
    private static let wines: Set<String> = [
        "sekt", "prosecco", "most", "sturm", "veltliner", "zweigelt", "riesling", "spritzer", "spritzwein",
    ]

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
        // "6er McNuggets", "10er Pack Eier"
        sub(#"\b(\d+)-?er\b[- ]?(pack(ung|erl)?|pkg|box)?\b"#, "$1 ")
        sub(#"\b(vorgestern|gestern|heute|(?:mon|diens|donners|frei|sams|sonn)tag|mittwoch)(abend|mittag|morgen|vormittag|nachmittag|nacht|früh)\b"#, "$1 $2")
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

    /// `weekday` is today's, Sunday being 1.
    static func parse(
        _ sentence: String, weekday: Int = Calendar.current.component(.weekday, from: Date())
    ) -> [MealPhrase] {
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
        /// Same for a trailing "… gestern".
        var dayRunStart = 0
        var skipping = false
        var negated = false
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
            if let value = numberWord(keys[index]) { return value }
            // Double() also reads "nan" and "inf", which are not amounts.
            guard let first = keys[index].first, first.isNumber || first == "." else { return nil }
            return Double(keys[index])
        }
        /// Days back from today, 0 for "heute".
        func dayOffset(_ index: Int) -> Int? {
            guard keys.indices.contains(index) else { return nil }
            if let offset = days[keys[index]] { return offset }
            guard let named = weekdays[keys[index]] else { return nil }
            // On a Monday, "am Montag" is last week's.
            let back = (weekday - named + 7) % 7
            return back == 0 ? -7 : -back
        }
        func mealName(_ index: Int) -> MealType? {
            guard keys.indices.contains(index) else { return nil }
            if let named = meals[keys[index]] { return named }
            // "gestern morgen", "am Morgen"; a bare "morgen" is tomorrow.
            let followsDay = dayOffset(index - 1) != nil || (index > 0 && keys[index - 1] == "am")
            guard followsDay else { return nil }
            return ["morgen": .breakfast, "nacht": .snack][keys[index]]
        }
        /// Nothing edible follows in this part: "… gestern Abend gegessen."
        func endsPart(_ index: Int) -> Bool {
            var j = index
            while !isBreak(j), noise.contains(keys[j]) || edgeFillers.contains(keys[j]) || dayOffset(j) != nil
                    || mealName(j) != nil || lastWords.contains(keys[j]) { j += 1 }
            return isBreak(j)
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
            if current.isTopping, words.count == 1, let last = phrases.indices.last,
               phrases[last].unit == nil, let unit = units[fold(words[0])] {
                // "ein Eis mit drei Kugeln" is one food with its amount.
                phrases[last].quantity = current.quantity
                phrases[last].isArticle = false
                phrases[last].unit = unit
                words = []
            }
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
            negated = false
            closed = false
        }
        func multiply(_ factor: Double) { current.quantity = (current.quantity ?? 1) * factor; current.isArticle = false }

        var i = 0
        while i < tokens.count {
            let key = keys[i]
            defer { i += 1 }

            if key == "," { flush(); continue }
            // "ohne Milch und Zucker" leaves out both, "ohne Milch und einen Apfel" does not.
            if negated, key == "und" || key == "u", i + 1 < keys.count, condiments.contains(keys[i + 1]), endsPart(i + 2) {
                continue
            }
            if conjunctions.contains(key) { flush(joinedByAnd: key == "und" || key == "u"); continue }

            if let named = mealName(i) {
                if !words.isEmpty, endsPart(i + 1) {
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
            if lastWords.contains(key), dayOffset(i + 1) != nil { continue }
            if let offset = dayOffset(i) {
                let named = offset == 0 ? nil : offset
                if endsPart(i + 1), !words.isEmpty || phrases.count > dayRunStart {
                    // "Pizza und Bier gestern": names the day of what came before.
                    for p in dayRunStart..<phrases.count { phrases[p].dayOffset = named }
                    dayRunStart = phrases.count + (words.isEmpty ? 0 : 1)
                } else {
                    if !words.isEmpty { flush() }
                    dayRunStart = phrases.count
                }
                day = named
                continue
            }
            if negations.contains(key) { skipping = true; negated = true; continue }
            // "Eierspeis aus 3 Eiern" describes the dish, it is not a second food.
            if key == "aus", !words.isEmpty, startsAmount(i + 1) { skipping = true; continue }
            if skipping, key == "mit", keys[i - 1] != "weder" { skipping = false; negated = false }
            if skipping || noise.contains(key) { continue }

            if key == "mit" {
                guard !words.isEmpty else { continue }
                // "Pizza mit 500 Kalorien"
                if number(i + 1) != nil, i + 2 < keys.count, units[keys[i + 2]]?.isEnergy == true { continue }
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
                // "ein Achtel Wein" is an eighth of a litre, not of a glass.
                if key == "achtel" || key == "viertel", i + 1 < keys.count,
                   keys[i + 1].hasSuffix("wein") || wines.contains(keys[i + 1]) {
                    current.unit = .measure(key == "achtel" ? 125 : 250)
                    if current.isArticle { current.isArticle = false }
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
                // "1000 kcal" without a food is nothing to look up.
                if units[key]?.isEnergy == true, isBreak(i + 1) { typed.removeLast(); continue }
                // A lone unit word is the food itself ("ein Riegel").
                if current.unit == nil, let unit = units[key], !isBreak(i + 1) { current.unit = unit; continue }
                words.append(tokens[i])
                continue
            }

            // An amount after the food: "Topfen 250 g" belongs to it, "Eier 200 g Topfen" starts the next one.
            if let value = number(i) {
                let unit = i + 1 < keys.count ? units[keys[i + 1]] : nil
                let end = unit == nil ? i + 1 : i + 2
                var trails = isBreak(end) || mealName(end) != nil || dayOffset(end) != nil || keys[end] == "mit"
                if unit?.isEnergy == true { trails = true }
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
