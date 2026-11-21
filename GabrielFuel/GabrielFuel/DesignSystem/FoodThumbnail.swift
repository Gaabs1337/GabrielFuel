import SwiftUI

struct FoodThumbnail: View {
    let foodName: String
    /// Optional meal context — when provided, tile uses that meal's tonal pair.
    /// When nil (e.g. food DB list), neutral grey from `bgTertiary`.
    let mealContext: MealType?
    let size: CGFloat
    /// Catalog category ("fruit", "meat" …) used when the name matches no emoji.
    let category: String?

    @AppStorage(FoodEmoji.overridesKey) private var overridesJSON = ""

    init(foodName: String, mealContext: MealType? = nil, size: CGFloat = 52, category: String? = nil) {
        self.foodName = foodName
        self.mealContext = mealContext
        self.size = size
        self.category = category
    }

    var body: some View {
        ZStack {
            if let emoji = FoodEmoji.resolve(name: foodName, category: category, overrides: FoodEmoji.decodeOverrides(overridesJSON)) {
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

// MARK: - Emoji picker

/// Lets the user pick the emoji for a food when the automatic match is wrong
/// or missing. The choice is stored per food name and used everywhere.
struct FoodEmojiPickerSheet: View {
    let foodName: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage(FoodEmoji.overridesKey) private var overridesJSON = ""
    @State private var custom = ""

    private static let groups: [(title: String, emojis: [String])] = [
        ("Obst", ["🍎", "🍏", "🍐", "🍊", "🍋", "🍌", "🍉", "🍇", "🍓", "🫐", "🍒", "🍑", "🥭", "🍍", "🥥", "🥝"]),
        ("Gemüse", ["🥦", "🥬", "🥒", "🌶️", "🫑", "🌽", "🥕", "🍅", "🍆", "🥔", "🍠", "🧅", "🧄", "🍄", "🥑", "🫛"]),
        ("Brot & Getreide", ["🍞", "🥖", "🥐", "🥨", "🥯", "🥞", "🧇", "🥣", "🍚", "🍝", "🍜", "🌾", "🫓", "🥟"]),
        ("Eiweiß", ["🥚", "🍳", "🍗", "🍖", "🥩", "🥓", "🐟", "🍣", "🦐", "🫘", "🥜", "🌰", "🧀", "🥛"]),
        ("Gerichte", ["🍕", "🍔", "🌭", "🥪", "🌮", "🌯", "🥙", "🧆", "🥗", "🍲", "🍛", "🥘", "🍱", "🍟"]),
        ("Süßes", ["🍰", "🎂", "🧁", "🍩", "🍪", "🍫", "🍬", "🍭", "🍮", "🍦", "🍨", "🍯", "🥧", "🍿"]),
        ("Getränke", ["☕", "🍵", "🧋", "🥤", "🧃", "🥛", "💧", "🍺", "🍷", "🥂", "🍸", "🧉", "🫖", "🍹"]),
        ("Sonstiges", ["💊", "🧂", "🫒", "🧈", "🥫", "🍽️", "🔥", "💪", "⭐️", "❤️"]),
    ]

    private var current: String? {
        FoodEmoji.resolve(name: foodName, category: nil, overrides: FoodEmoji.decodeOverrides(overridesJSON))
    }
    private var hasOverride: Bool {
        FoodEmoji.decodeOverrides(overridesJSON)[FoodEmoji.overrideKey(for: foodName)] != nil
    }

    /// First real emoji in the text (digits and letters also carry `isEmoji`).
    static func firstEmoji(in text: String) -> String? {
        text.first { char in
            guard let scalar = char.unicodeScalars.first, scalar.properties.isEmoji else { return false }
            return scalar.properties.isEmojiPresentation || char.unicodeScalars.count > 1
        }.map(String.init)
    }

    private func pick(_ emoji: String?) {
        FoodEmoji.setOverride(emoji, for: foodName)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismiss()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        FoodThumbnail(foodName: foodName, size: 56)
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(foodName).font(.appHeadline).foregroundStyle(Color.textPrimary).lineLimit(2)
                            Text("Gilt überall, wo du es loggst").font(.appCaption).foregroundStyle(Color.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 10) {
                        TextField("Eigenes Emoji", text: $custom)
                            .font(.system(size: 22))
                            .padding(.horizontal, 14)
                            .frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.bgTertiary))
                            .accessibilityIdentifier("emojiPicker.custom")
                        Button("Übernehmen") {
                            if let emoji = Self.firstEmoji(in: custom) { pick(emoji) }
                        }
                        .font(.appBody.weight(.semibold))
                        .foregroundStyle(Color.seaGlass)
                        .disabled(custom.isEmpty)
                    }

                    ForEach(Self.groups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.title.uppercased())
                                .font(.appPill).tracking(1.05).foregroundStyle(Color.textTertiary)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                                ForEach(group.emojis, id: \.self) { emoji in
                                    let selected = hasOverride && current == emoji
                                    Button { pick(emoji) } label: {
                                        Text(emoji)
                                            .font(.system(size: 26))
                                            .frame(maxWidth: .infinity, minHeight: 46)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(selected ? Color.seaGlass.opacity(0.22) : Color.bgTertiary)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .strokeBorder(selected ? Color.seaGlass : .clear, lineWidth: 1.5)
                                            )
                                    }
                                    .buttonStyle(PremiumPressStyle())
                                    .accessibilityLabel(emoji)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Emoji wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                if hasOverride {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Automatisch") { pick(nil) }
                            .accessibilityIdentifier("emojiPicker.reset")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Identifiable wrapper so a food name can drive `.sheet(item:)`.
struct EmojiPickTarget: Identifiable {
    let name: String
    var id: String { name }
}

#Preview {
    HStack(spacing: 12) {
        FoodThumbnail(foodName: "Bio Apfel", mealContext: .breakfast)
        FoodThumbnail(foodName: "Hähnchen Brust", mealContext: .lunch)
        FoodThumbnail(foodName: "Quark", mealContext: nil)
    }
    .padding()
}
