import AppIntents
import Foundation
import SwiftData
import SwiftUI

extension MealSentenceItem {
    var grams: Double {
        guard let source = match?.portionSource else { return 0 }
        return source.option(at: optionIndex).gramEquivalent * quantity
    }

    var kcal: Double { match?.portionSource.totals(grams: grams).kcal ?? 0 }

    /// "2 Stück", "1½ Tassen", or nil when the amount is plain grams.
    var countText: String? {
        guard let option = match?.portionSource.option(at: optionIndex), !option.isBaseUnit else { return nil }
        let whole = quantity.rounded(.down)
        let count: String
        if let glyph = PortionSource.fractionGlyph(quantity - whole) {
            count = (whole > 0 ? "\(Int(whole))" : "") + glyph
        } else {
            count = quantity.formatted(.number.precision(.fractionLength(0...2)))
        }
        return "\(count) \(quantity > 1 ? Self.plurals[option.name] ?? option.name : option.name)"
    }

    var gramsText: String {
        "\(grams.formatted(.number.precision(.fractionLength(0...1)))) \(match?.portionSource.baseUnit ?? "g")"
    }

    /// "2 Stück · 100 g", or just "250 g".
    var amountText: String {
        guard match != nil else { return "" }
        return countText.map { "\($0) · \(gramsText)" } ?? gramsText
    }

    private static let plurals = ["Portion": "Portionen", "Tasse": "Tassen", "Scheibe": "Scheiben", "Flasche": "Flaschen", "Dose": "Dosen"]

    /// The day the sentence names ("gestern"), else `fallback`.
    func day(fallback: Date) -> Date {
        guard let dayOffset else { return fallback }
        return Calendar.current.date(byAdding: .day, value: dayOffset, to: Calendar.current.startOfDay(for: Date())) ?? fallback
    }

    /// "Gestern", "Vorgestern" or the weekday; nil for today.
    static func dayName(_ offset: Int?) -> String? {
        switch offset {
        case nil, 0: return nil
        case -1: return "Gestern"
        case -2: return "Vorgestern"
        case let offset?:
            let calendar = Calendar.current
            let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: Date())) ?? Date()
            return date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_AT")))
        }
    }

    func draft(mealType fallbackMeal: MealType, date: Date) -> FoodLogDraft? {
        guard isLoggable, let match else { return nil }
        let source = match.portionSource
        let totals = source.totals(grams: grams)
        let micros = source.micros(grams: grams)
        var foodItem: FoodItem?, catalogFood: GenericFood?, product: OFFProduct?
        switch match {
        case .local(let item): foodItem = item
        case .generic(let food): catalogFood = food
        case .off(let found): product = found
        }
        return FoodLogDraft(
            foodItem: foodItem, catalogFood: catalogFood, offProduct: product,
            foodName: match.displayName, servings: quantity, servingLabel: source.option(at: optionIndex).name,
            calories: totals.kcal, protein: totals.protein, carbs: totals.carbs, fat: totals.fat,
            sugar: micros.sugar, fiber: micros.fiber, salt: micros.salt,
            mealType: meal ?? fallbackMeal, date: day(fallback: date)
        )
    }
}

/// One spoken meal, understood but not logged yet.
@MainActor
struct SpokenMeal {
    let items: [MealSentenceItem]
    let drafts: [FoodLogDraft]
    /// Words no food was found for.
    let unknown: [String]

    /// Uses the same history as the "Satz" mode: own foods and last amounts win.
    init(_ sentence: String, context: ModelContext, now: Date = Date()) {
        let meal = MealType.suggestedForCurrentTime(now)
        let foods = (try? context.fetch(FetchDescriptor<FoodItem>())) ?? []
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? .distantPast
        let logs = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.createdAt >= cutoff }))) ?? []
        let resolver = MealSentenceResolver()
        resolver.updateHistory(
            localItems: foods,
            recentIds: Set(FoodDatabaseViewModel.recentLogScores(logs, now: now).filter { $0.value > 0 }.keys)
        ) { item, named in
            FoodLogger.mostRecentEntry(for: item, mealType: named ?? meal, in: context).map { ($0.servings, $0.servingLabel) }
        }
        items = resolver.resolve(sentence)
        drafts = items.compactMap { $0.draft(mealType: meal, date: now) }
        unknown = items.filter { $0.match == nil && !$0.isCalorieFree }.map(\.sourceText)
    }

    var totalKcal: Int { Int(drafts.reduce(0) { $0 + $1.calories }.rounded()) }

    private var unknownText: String {
        unknown.isEmpty ? "" : " Nicht gefunden: \(unknown.formatted(.list(type: .and).locale(Self.german)))."
    }

    /// Siri reads no question marks from the card, so doubts are said out loud.
    private var doubtText: String {
        func names(_ confidence: MealMatchConfidence) -> String? {
            let found = items.filter { $0.isLoggable && $0.confidence == confidence }.map(\.sourceText)
            return found.isEmpty ? nil : found.formatted(.list(type: .and).locale(Self.german))
        }
        return (names(.unsure).map { " Nicht ganz sicher bei: \($0)." } ?? "")
            + (names(.guessedAmount).map { " Menge geschätzt bei: \($0)." } ?? "")
    }

    /// Where it goes, so a wrong meal or day is heard before it is logged.
    private var target: String {
        let calendar = Calendar.current
        let targets = drafts.reduce(into: [String]()) { list, draft in
            let offset = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: draft.date)
            ).day
            let day = MealSentenceItem.dayName(offset).map { (offset ?? 0) < -2 ? " am \($0)" : " \($0.lowercased())" } ?? ""
            let text = draft.mealType.rawValue + day
            if !list.contains(text) { list.append(text) }
        }
        return targets.formatted(.list(type: .and).locale(Self.german))
    }

    var question: String {
        let foods = items.filter(\.isLoggable).map { item in
            // Read aloud, "Kaffee (Getränk)" is just "Kaffee".
            let name = (item.match?.displayName ?? "").replacingOccurrences(of: " \\([^)]*\\)", with: "", options: .regularExpression)
            return "\(item.countText ?? item.gramsText) \(name)"
        }
        return "\(foods.formatted(.list(type: .and).locale(Self.german)))\(foods.count == 1 ? "," : ". Zusammen") \(totalKcal) Kilokalorien für \(target).\(doubtText)\(unknownText) Eintragen?"
    }

    var confirmation: String { "Eingetragen: \(totalKcal) Kilokalorien für \(target).\(unknownText)" }

    /// What to say when there is nothing to log.
    var nothingToLog: String {
        if items.contains(where: \.isCalorieFree), unknown.isEmpty { return "Das hat keine Kalorien, da gibt es nichts einzutragen." }
        return "Das habe ich leider nicht verstanden. Sag zum Beispiel: zwei Semmeln mit Butter und ein Kaffee."
    }

    private static let german = Locale(identifier: "de_AT")
}

/// "Essen loggen in GabrielFuel" → "Was hast du gegessen?" → reads it back → logs.
/// Nothing is written before the user confirms, and the app stays closed.
struct LogMealShortcut: AppIntent {
    static var title: LocalizedStringResource = "Mahlzeit ansagen"
    static var description = IntentDescription("Sag in einem Satz, was du gegessen hast. GabrielFuel trägt es nach deiner Bestätigung ein.")

    @Parameter(title: "Mahlzeit", requestValueDialog: "Was hast du gegessen?")
    var sentence: String

    /// The system's own labels stay English in an app without a German bundle.
    private static let confirmLabels = ConfirmationActionName.custom(
        acceptLabel: "Eintragen", acceptAlternatives: ["Ja", "Passt", "Hinzufügen"],
        denyLabel: "Abbrechen", denyAlternatives: ["Nein", "Stopp"], destructive: false
    )

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$sentence) eintragen")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let controller = PersistentStoreController.current, controller.isReady else {
            return .result(dialog: "Deine Daten sind gerade nicht verfügbar. Bitte öffne GabrielFuel.")
        }
        let context = controller.container.mainContext
        let meal = SpokenMeal(sentence, context: context)
        guard !meal.drafts.isEmpty else { return .result(dialog: "\(meal.nothingToLog)") }

        let card = SpokenMealView(items: meal.items.filter(\.isLoggable), totalKcal: meal.totalKcal)
        if #available(iOS 18.0, *) {
            try await requestConfirmation(actionName: Self.confirmLabels, dialog: "\(meal.question)") { card }
        } else {
            try await requestConfirmation(result: .result(dialog: "\(meal.question)", view: card), confirmationActionName: Self.confirmLabels)
        }

        let settings = (try? context.fetch(FetchDescriptor<UserSettings>()))?.first
        let entries = FoodLogger.logBatch(meal.drafts, context: context, healthKit: HealthKitService(), settings: settings)
        // The app is suspended once the intent returns, so finish Health and the
        // fasting reminders first.
        await FoodLogger.healthMirror?.value
        await FastingStore.shared.syncSideEffectsAsync()
        guard !entries.isEmpty else { return .result(dialog: "Das konnte nicht gespeichert werden. Bitte versuche es noch einmal.") }
        return .result(dialog: "\(meal.confirmation)")
    }
}

/// The card Siri shows above the question.
private struct SpokenMealView: View {
    let items: [MealSentenceItem]
    let totalKcal: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { item in
                HStack(spacing: 10) {
                    FoodThumbnail(foodName: item.match?.displayName ?? "", size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.match?.displayName ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                        if item.confidence == .sure {
                            Text(item.amountText).font(.caption).foregroundStyle(.secondary)
                        } else {
                            Label(item.confidence == .unsure ? "Bitte prüfen · \(item.amountText)" : "Menge geschätzt · \(item.amountText)",
                                  systemImage: "questionmark.circle.fill")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer(minLength: 8)
                    Text("\(Int(item.kcal.rounded()))").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            if items.count > 1 {
                Divider()
                HStack {
                    Text("Zusammen")
                    Spacer()
                    Text("\(totalKcal) kcal").monospacedDigit()
                }
                .font(.subheadline.weight(.bold))
            }
        }
        .padding()
    }
}
