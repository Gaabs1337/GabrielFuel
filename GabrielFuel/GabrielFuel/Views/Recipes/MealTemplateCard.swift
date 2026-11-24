import SwiftUI

/// Premium card for a saved meal on the Mahlzeiten tab: ingredient emoji
/// stack, kcal, a macro split bar and a one-tap "log into the current meal"
/// pill that names the slot it lands in.
struct MealTemplateCard: View {
    let recipe: Recipe
    let onOpen: () -> Void
    let onLog: () -> Void
    let onToggleFavorite: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var logPulse = 0

    private var targetMeal: MealType { MealType.suggestedForCurrentTime() }
    private var kcal: Int { Int(recipe.caloriesPerServing.rounded()) }

    private var lastUsedText: String? {
        guard let last = recipe.lastUsedAt else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: last),
                                                   to: Calendar.current.startOfDay(for: Date())).day ?? 0
        switch days {
        case ..<1: return "Heute geloggt"
        case 1: return "Gestern geloggt"
        default: return "Vor \(days) Tagen"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Button(action: onOpen) {
                    HStack(alignment: .center, spacing: 12) {
                        IngredientStack(names: recipe.ingredients
                            .sorted { $0.calories > $1.calories }
                            .map(\.foodName), fallback: recipe.name)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text(recipe.name)
                                    .font(.appHeadline)
                                    .foregroundStyle(Color.textPrimary)
                                    .lineLimit(1)
                                if recipe.isFavorite {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.seaGlass)
                                }
                            }
                            Text(subtitle)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Menu {
                    Button(action: onToggleFavorite) {
                        Label(recipe.isFavorite ? "Aus Favoriten entfernen" : "Als Favorit markieren",
                              systemImage: recipe.isFavorite ? "star.slash" : "star")
                    }
                    Button(action: onEdit) { Label("Bearbeiten", systemImage: "pencil") }
                    Button(role: .destructive, action: onDelete) { Label("Löschen", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Aktionen für \(recipe.name)")
            }

            MacroSplitBar(protein: recipe.proteinPerServing,
                          carbs: recipe.carbsPerServing,
                          fat: recipe.fatPerServing)

            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .lastTextBaseline, spacing: 3) {
                    Text("\(kcal.formatted())")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.textPrimary)
                    Text("kcal")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }

                Spacer()

                Button {
                    logPulse += 1
                    onLog()
                } label: {
                    HStack(spacing: 6) {
                        Text(MealChipPicker.emoji(targetMeal))
                        Text("Loggen")
                            .font(.appBody.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        Capsule().fill(LinearGradient(colors: [Color.seaGlass, Color.seaGlass.opacity(0.78)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .shadow(color: Color.seaGlass.opacity(0.35), radius: 8, y: 3)
                }
                .buttonStyle(PremiumPressStyle())
                .sensoryFeedback(.success, trigger: logPulse)
                .accessibilityLabel("\(recipe.name) sofort loggen")
                .accessibilityIdentifier("meals.log.\(recipe.name)")
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(alignment: .topLeading) {
                    // Soft brand glow behind the emoji stack.
                    RadialGradient(colors: [Color.seaGlass.opacity(0.16), .clear],
                                   center: .topLeading, startRadius: 0, endRadius: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .allowsHitTesting(false)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                }
        )
    }

    private var subtitle: String {
        var parts = ["\(recipe.ingredients.count) Zutat\(recipe.ingredients.count == 1 ? "" : "en")"]
        if recipe.servingsYield != 1 { parts.append("pro Portion") }
        if let lastUsedText { parts.append(lastUsedText) }
        return parts.joined(separator: " · ")
    }
}

/// Up to three overlapping ingredient emoji, largest-calorie first.
struct IngredientStack: View {
    let names: [String]
    let fallback: String

    var body: some View {
        let shown = Array((names.isEmpty ? [fallback] : names).prefix(3))
        ZStack(alignment: .leading) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, name in
                FoodThumbnail(foodName: name, mealContext: nil, size: 38)
                    .overlay(Circle().strokeBorder(Color.bgSecondary, lineWidth: 2.5))
                    .offset(x: CGFloat(index) * 22)
                    .zIndex(Double(3 - index))
            }
        }
        .frame(width: 38 + CGFloat(max(0, shown.count - 1)) * 22, height: 38, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// Protein/carbs/fat as one proportional bar (by kcal share) with gram labels.
struct MacroSplitBar: View {
    let protein: Double?
    let carbs: Double?
    let fat: Double?

    var body: some View {
        let p = (protein ?? 0) * 4, c = (carbs ?? 0) * 4, f = (fat ?? 0) * 9
        let total = max(p + c + f, 1)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 3) {
                    segment(Macro.protein.pair.bg, width: geo.size.width * p / total)
                    segment(Macro.carbs.pair.bg, width: geo.size.width * c / total)
                    segment(Macro.fat.pair.bg, width: geo.size.width * f / total)
                }
            }
            .frame(height: 7)
            .background(Capsule().fill(Color.white.opacity(0.05)))
            HStack(spacing: 12) {
                label("P", protein, Macro.protein.pair.bg)
                label("K", carbs, Macro.carbs.pair.bg)
                label("F", fat, Macro.fat.pair.bg)
            }
        }
    }

    private func segment(_ color: Color, width: CGFloat) -> some View {
        Capsule().fill(color).frame(width: max(0, width - 2))
    }

    private func label(_ letter: String, _ grams: Double?, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(letter) \(grams.map { "\(Int($0.rounded())) g" } ?? "–")")
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
        }
    }
}

/// Empty Mahlzeiten tab: explains the payoff and offers the first template.
struct MealsEmptyHero: View {
    let onCreate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: -10) {
                ForEach(["🥣", "🍌", "🥛"], id: \.self) { emoji in
                    Text(emoji)
                        .font(.system(size: 26))
                        .frame(width: 50, height: 50)
                        .background(Circle().fill(Color.bgTertiary))
                        .overlay(Circle().strokeBorder(Color.bgSecondary, lineWidth: 3))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Dein Frühstück in einem Tap")
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                Text("Speichere, was du oft isst, als Mahlzeit. Danach loggst du alles zusammen mit einem Tipp, direkt in die passende Tageszeit.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                step("1", "Zutaten auswählen, z. B. Haferflocken, Banane, Milch")
                step("2", "Namen geben und speichern")
                step("3", "Ab jetzt: „Loggen“ tippen, fertig")
            }
            Button(action: onCreate) {
                Label("Erste Mahlzeit anlegen", systemImage: "plus")
                    .font(.appBody.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [Color.seaGlass, Color.seaGlass.opacity(0.78)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .shadow(color: Color.seaGlass.opacity(0.35), radius: 12, y: 4)
            }
            .buttonStyle(PremiumPressStyle())
            .accessibilityIdentifier("meals.createFirst")
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay {
                    RadialGradient(colors: [Color.seaGlass.opacity(0.22), .clear],
                                   center: .topTrailing, startRadius: 0, endRadius: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .allowsHitTesting(false)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                }
        )
    }

    private func step(_ number: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Text(number)
                .font(.appCaption.weight(.heavy))
                .foregroundStyle(Color.seaGlass)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.seaGlass.opacity(0.15)))
            Text(text)
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
    }
}
