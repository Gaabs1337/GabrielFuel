import SwiftUI

struct FoodThumbnail: View {
    let foodName: String
    /// Optional meal context — when provided, tile uses that meal's tonal pair.
    /// When nil (e.g. food DB list), neutral grey from `bgTertiary`.
    let mealContext: MealType?
    let size: CGFloat
    /// Catalog category ("fruit", "meat" …) used when the name matches no emoji.
    let category: String?

    init(foodName: String, mealContext: MealType? = nil, size: CGFloat = 52, category: String? = nil) {
        self.foodName = foodName
        self.mealContext = mealContext
        self.size = size
        self.category = category
    }

    var body: some View {
        ZStack {
            if let emoji = FoodEmoji.match(name: foodName, category: category) {
                // Emoji bring their own colour; a neutral tile keeps them clean.
                Color.bgTertiary
                Text(emoji)
                    .font(.system(size: size * 0.54))
            } else {
                gradient
                Text(Self.smartInitial(for: foodName))
                    .font(.system(size: size * 0.45, weight: .heavy, design: .rounded))
                    .foregroundStyle(fgColor)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(foodName)
    }

    // MARK: - Tint

    private var bgColor: Color {
        mealContext?.pair.bg ?? Color.bgTertiary
    }

    private var fgColor: Color {
        mealContext?.pair.fg ?? Color.textSecondary
    }

    private var gradient: some View {
        LinearGradient(
            colors: [bgColor.opacity(0.20), bgColor.opacity(0.10)],
            startPoint: .top, endPoint: .bottom
        )
    }

    // MARK: - Smart initial

    /// Common German + English food-database filler words that should not influence
    /// the displayed initial. Allocated once at type level (not per-render).
    static let stopWords: Set<String> = [
        // generic / quality
        "bio", "eco", "öko", "natur", "frisch", "gesund",
        "premium", "original", "classic",
        // fat / sugar / lactose / gluten
        "haltbar", "halbfett", "vollfett", "light", "zero",
        "fettarm", "fettreduziert", "zuckerfrei", "laktosefrei", "glutenfrei",
        // diet styles
        "vegan", "vegetarisch",
        // preparation
        "gekocht", "roh", "gebraten", "gegrillt",
        // English equivalents
        "low-fat", "sugar-free", "fat-free", "organic"
    ]

    /// Smart initial: filters out generic food stop-words, takes first letter of
    /// the first 1–2 significant words.
    /// "Bio Apfel" → "A", "Hähnchen Brust" → "HB", "Bio" → "·", "" → "·".
    /// Tokenizes on non-letter chars (so hyphens, digits, punctuation are separators).
    static func smartInitial(for name: String, stopWords: Set<String> = FoodThumbnail.stopWords) -> String {
        let words = name
            .split { !$0.isLetter }
            .map(String.init)
            .filter { !stopWords.contains($0.lowercased()) && !$0.isEmpty }
        guard !words.isEmpty else { return "·" }
        let letters = words.prefix(2).compactMap { $0.first }.map(String.init)
        return letters.joined().uppercased()
    }
}

#Preview {
    HStack(spacing: 12) {
        FoodThumbnail(foodName: "Bio Apfel", mealContext: .breakfast)
        FoodThumbnail(foodName: "Hähnchen Brust", mealContext: .lunch)
        FoodThumbnail(foodName: "Quark", mealContext: nil)
    }
    .padding()
}
