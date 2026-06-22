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
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Split normalized text into tokens.
    static func tokens(_ s: String) -> [String] {
        normalize(s).split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    /// A single-token match key with a trailing German plural suffix stripped
    /// ("bananen" -> "banane"). Only meaningful for single-word foods; multi-word
    /// names use token matching.
    static func matchKey(_ s: String) -> String {
        let n = normalize(s)
        if let irregular = irregularSingulars[n] { return irregular }
        for suffix in ["en", "n", "e", "s"] where n.count > suffix.count + 2 && n.hasSuffix(suffix) {
            return String(n.dropLast(suffix.count))
        }
        return n
    }

    /// German umlaut-plural irregulars we care about for staples.
    private static let irregularSingulars: [String: String] = [
        "aepfel": "apfel"   // Äpfel -> Apfel
    ]
}
