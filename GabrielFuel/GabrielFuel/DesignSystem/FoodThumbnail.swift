import SwiftUI

struct FoodThumbnail: View {
    let foodName: String
    /// Optional meal context — when provided, tile uses that meal's tonal pair.
    /// When nil (e.g. food DB list), neutral grey from `bgTertiary`.
    let mealContext: MealType?
    let size: CGFloat

    init(foodName: String, mealContext: MealType? = nil, size: CGFloat = 52) {
        self.foodName = foodName
        self.mealContext = mealContext
        self.size = size
    }

    var body: some View {
        ZStack {
            gradient
            Text(Self.smartInitial(for: foodName))
                .font(.system(size: size * 0.45, weight: .heavy, design: .rounded))
                .foregroundStyle(fgColor)
            // fork.knife watermark — intentionally clipped at bottom-right by the rounded rect for an "embossed corner" feel.
            Image(systemName: "fork.knife")
                .font(.system(size: size * 0.28, weight: .semibold))
                .foregroundStyle(fgColor.opacity(0.18))
                .offset(x: size * 0.28, y: size * 0.28)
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
