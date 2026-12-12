import Foundation

/// German-aware normalization for food-search matching. Pure & deterministic.
enum FoodTextNormalizer {
    /// Lowercase, trim, fold umlauts/ß to ASCII digraphs. Keeps letters/digits/spaces.
    static func normalize(_ s: String) -> String {
        let folded = s.lowercased()
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
        let cleaned = folded.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) { return Character(scalar) }
            return " "
        }
        return String(cleaned)
            .split(separator: " ")
            .map { token in austrianAliases[String(token)] ?? String(token) }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Split normalized text into tokens.
    static func tokens(_ s: String) -> [String] {
        normalize(s).split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    /// Shared catalog/local matching. Every query token may be a prefix ("prot kaf"),
    /// while full normalized substrings and singular/plural keys remain fast paths.
    static func matches(query: String, candidate: String) -> Bool {
        let nq = normalize(query)
        let nc = normalize(candidate)
        guard !nq.isEmpty, !nc.isEmpty else { return false }
        if nc.contains(nq) || matchKey(fromNormalized: nc) == matchKey(fromNormalized: nq) { return true }
        let queryTokens = nq.split(separator: " ").map(String.init)
        let candidateTokens = nc.split(separator: " ").map(String.init)
        return !queryTokens.isEmpty && queryTokens.allSatisfy { queryToken in
            candidateTokens.contains { $0.hasPrefix(queryToken) }
        }
    }

    /// A single-token match key with a trailing German plural suffix stripped
    /// ("bananen" -> "banane"). Only meaningful for single-word foods; multi-word
    /// names use token matching.
    static func matchKey(_ s: String) -> String {
        matchKey(fromNormalized: normalize(s))
    }

    static func matchKey(fromNormalized n: String) -> String {
        if let irregular = irregularSingulars[n] { return irregular }
        for suffix in ["en", "n", "e", "s"] where n.count > suffix.count + 2 && n.hasSuffix(suffix) {
            return String(n.dropLast(suffix.count))
        }
        return n
    }

    /// German umlaut-plural irregulars we care about for staples.
    private static let irregularSingulars: [String: String] = [
        "aepfel": "apfel",   // Äpfel -> Apfel
        "eier": "ei",        // Eier -> Ei
        "brote": "brot",     // Brote -> Brot
        "nuesse": "nuss",    // Nüsse -> Nuss
    ]

    /// Common Austrian names mapped to the wording used by BLS/OpenFoodFacts.
    /// This keeps the shipped German catalog useful across the whole DACH region.
    private static let austrianAliases: [String: String] = [
        "topfen": "quark",
        "erdaepfel": "kartoffel",
        "erdaepfeln": "kartoffel",
        "paradeiser": "tomate",
        "faschiertes": "hackfleisch",
        "melanzani": "aubergine",
        "karfiol": "blumenkohl",
        "kohlsprossen": "rosenkohl",
        "kukuruz": "mais",
        "marille": "aprikose",
        "marillen": "aprikose",
        "ribisel": "johannisbeere",
        "obers": "sahne",
        "schlagobers": "schlagsahne",
        "semmel": "broetchen",
        "semmeln": "broetchen",
        "staubzucker": "puderzucker",
        "germ": "hefe",
        "fisolen": "bohne",
        "fisole": "bohne",
        "schwammerl": "champignon",
        "schwammerln": "champignon",
        "eierschwammerl": "pfifferling",
        "eierschwammerln": "pfifferling",
        "vogerlsalat": "feldsalat",
        "kren": "meerrettich",
        "zwetschke": "zwetschge",
        "zwetschken": "zwetschge",
        "ribisl": "johannisbeere",
        "powidl": "pflaumenmus",
        "eierspeis": "ruehrei",
        "eierspeise": "ruehrei",
        "topfenstrudel": "quarkstrudel",
        "topfenknoedel": "quarkknoedel",
        "hendl": "haehnchen",
        "hendln": "haehnchen"
    ]
}
