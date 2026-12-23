import SwiftData
import XCTest
@testable import GabrielFuel

final class MealSentenceParserTests: XCTestCase {
    private func parse(_ s: String) -> [MealPhrase] { MealSentenceParser.parse(s) }
    private func foods(_ s: String) -> [String] { parse(s).map(\.food) }

    func test_splitsFoodsAndCounts() {
        let p = parse("Ich hab heute 2 Semmeln und einen Apfel gegessen.")
        XCTAssertEqual(p.map(\.food), ["Semmeln", "Apfel"])
        XCTAssertEqual(p.map(\.quantity), [2, 1])
        XCTAssertEqual(p.map(\.isArticle), [false, true])
    }

    func test_weightsInFrontAndBehind() {
        for sentence in ["250g Topfen", "Topfen 250 g", "25 dag Topfen", "0,25 kg Topfen"] {
            let p = parse(sentence)
            XCTAssertEqual(p.map(\.food), ["Topfen"], sentence)
            guard case .measure(let grams) = p[0].unit else { return XCTFail(sentence) }
            XCTAssertEqual((p[0].quantity ?? 0) * grams, 250, accuracy: 0.001, sentence)
        }
        XCTAssertEqual(parse("Haferflocken 50g Milch 200ml 1 Banane").map(\.quantity), [50, 200, 1])
        XCTAssertEqual(parse("Banane 200 g Topfen").map(\.quantity), [nil, 200])
    }

    func test_fractionsAndNumberWords() {
        XCTAssertEqual(parse("halbe Avocado")[0].quantity, 0.5)
        XCTAssertEqual(parse("1/2 Apfel")[0].quantity, 0.5)
        XCTAssertEqual(parse("1½ Semmeln")[0].quantity, 1.5)
        XCTAssertEqual(parse("eineinhalb Semmeln")[0].quantity, 1.5)
        XCTAssertEqual(parse("ein paar Nüsse")[0].quantity, 3)
        XCTAssertEqual(parse("ein Paar Frankfurter")[0].quantity, 2)
        XCTAssertEqual(parse("2x Semmel")[0].quantity, 2)
        XCTAssertEqual(parse("eine Halbe Bier")[0].unit, .measure(500))
    }

    func test_mealsAndDays() {
        let p = parse("Frühstück: 2 Eier\nMittag: Schnitzel\nAbend: Suppe")
        XCTAssertEqual(p.map(\.meal), [.breakfast, .lunch, .dinner])
        XCTAssertEqual(parse("2 Eier und Brot zum Frühstück, Suppe zu Mittag").map(\.meal), [.breakfast, .breakfast, .lunch])
        let yesterday = parse("gestern Abend Pizza und zwei Bier")
        XCTAssertEqual(yesterday.map(\.dayOffset), [-1, -1])
        XCTAssertEqual(yesterday.map(\.meal), [.dinner, .dinner])
        XCTAssertEqual(parse("Pizza gestern").map(\.dayOffset), [-1])
        XCTAssertNil(parse("Pizza")[0].meal)
    }

    func test_ignoresWhatWasNotEaten() {
        XCTAssertEqual(foods("Kaffee ohne Zucker, Apfel"), ["Kaffee", "Apfel"])
        XCTAssertEqual(foods("Eierspeis aus 3 Eiern"), ["Eierspeis"])
        XCTAssertEqual(foods("um 12:30 Uhr Leberkässemmel"), ["Leberkässemmel"])
        XCTAssertEqual(foods("nichts"), [])
        XCTAssertEqual(foods("  , und . mit "), [])
    }

    func test_leavesOutBothAfterOhne() {
        XCTAssertEqual(foods("Kaffee ohne Milch und Zucker"), ["Kaffee"])
        XCTAssertEqual(foods("Kaffee ohne Milch oder Zucker und ein Apfel"), ["Kaffee", "Apfel"])
        XCTAssertEqual(foods("Kaffee weder mit Milch noch Zucker"), ["Kaffee"])
        XCTAssertEqual(foods("Semmel ohne Butter und einen Apfel"), ["Semmel", "Apfel"])
        XCTAssertEqual(foods("Semmel ohne Butter und Milch mit Honig"), ["Semmel", "Milch mit Honig"])
    }

    func test_spokenNumbers() {
        let words: [(String, Double)] = [
            ("dreizehn", 13), ("zwanzig", 20), ("fuenfundzwanzig", 25), ("hundert", 100), ("hundertfuenfzig", 150),
            ("zweihundert", 200), ("zweihundertfuenfzig", 250), ("dreihundertfuenfunddreissig", 335), ("tausend", 1000),
        ]
        for (word, value) in words { XCTAssertEqual(MealSentenceParser.numberWord(word), value, word) }
        for word in ["hund", "wunderbar", "hundertwasser", "und", "nan", "inf"] { XCTAssertNil(MealSentenceParser.numberWord(word), word) }
        XCTAssertEqual(parse("zweihundert Gramm Topfen")[0].quantity, 200)
        XCTAssertEqual(foods("Nan"), ["Nan"], "the bread, not \"not a number\"")
    }

    func test_partsAndPacks() {
        XCTAssertEqual(parse("zwei Drittel Pizza")[0].quantity ?? 0, 2.0 / 3, accuracy: 0.001)
        XCTAssertEqual(parse("ein Achtel Wein")[0].unit, .measure(125))
        XCTAssertEqual(parse("ein Viertel Rotwein")[0].unit, .measure(250))
        XCTAssertEqual(parse("zwei Achtel Wein")[0].quantity, 2)
        XCTAssertEqual(parse("eine viertel Pizza")[0].quantity, 0.25)
        XCTAssertEqual(parse("6er McNuggets").map(\.quantity), [6])
        XCTAssertEqual(parse("10er Packung Eier").map(\.food), ["Eier"])
        XCTAssertEqual(parse("eine Tafel Schokolade")[0].unit, .household("Tafel", 100))
    }

    func test_eachFoodKeepsItsDay() {
        func days(_ s: String, weekday: Int = 4) -> [Int?] { MealSentenceParser.parse(s, weekday: weekday).map(\.dayOffset) }
        XCTAssertEqual(days("zwei Eier und gestern Pizza"), [nil, -1])
        XCTAssertEqual(days("heute zwei Eier, gestern eine Pizza"), [nil, -1])
        XCTAssertEqual(days("gestern Pizza, heute Suppe"), [-1, nil])
        XCTAssertEqual(days("Suppe gestern und Brot heute"), [-1, nil])
        XCTAssertEqual(days("Pizza und Bier gestern Abend gegessen"), [-1, -1])
        // Wednesday is 4.
        XCTAssertEqual(days("am Montag eine Pizza"), [-2])
        XCTAssertEqual(days("eine Pizza am letzten Donnerstag"), [-6])
        XCTAssertEqual(days("am Mittwoch Suppe"), [-7], "today's name means last week")
        XCTAssertEqual(MealSentenceParser.parse("am Montag eine Pizza", weekday: 4).map(\.food), ["Pizza"])
        let evening = MealSentenceParser.parse("Montagabend Pizza", weekday: 4)
        XCTAssertEqual(evening.map(\.food), ["Pizza"])
        XCTAssertEqual(evening.map(\.meal), [.dinner])
    }

    func test_mealNamedAtTheEnd() {
        XCTAssertEqual(parse("Ich hab zwei Eier zum Frühstück gegessen").map(\.meal), [.breakfast])
        let morning = parse("heute Morgen ein Kaffee")
        XCTAssertEqual(morning.map(\.food), ["Kaffee"])
        XCTAssertEqual(morning.map(\.meal), [.breakfast])
        XCTAssertEqual(foods("vorhin aß ich eine Banane"), ["Banane"])
    }

    func test_caloriesAreAnAmount() {
        for sentence in ["500 kcal Pizza", "Pizza 500 Kalorien", "Pizza mit 500 kcal"] {
            let p = parse(sentence)
            XCTAssertEqual(p.map(\.food), ["Pizza"], sentence)
            XCTAssertEqual(p.first?.unit, .energy(1), sentence)
            XCTAssertEqual(p.first?.quantity, 500, sentence)
        }
        XCTAssertEqual(foods("1000 kcal"), [])
    }

    func test_looksLikeMeal_onlyForDescriptions() {
        XCTAssertTrue(MealSentenceParser.looksLikeMeal("2 Eier und Toast"))
        XCTAssertTrue(MealSentenceParser.looksLikeMeal("250g Topfen"))
        for name in ["Banane", "Milch 3,5 %", "Schnitzel mit Pommes", "Thunfisch in Öl", ""] {
            XCTAssertFalse(MealSentenceParser.looksLikeMeal(name), name)
        }
    }

    func test_neverCrashesOnPartialInput() {
        let sentence = "Gestern Abend 2 große Semmeln mit 1/2 EL Butter ohne Salz, Milch 200 ml x2 und 1½ Bier zu Mittag"
        for end in sentence.indices {
            _ = parse(String(sentence[..<end]))
            _ = parse(String(sentence[end...]))
        }
    }
}

@MainActor
final class MealSentenceResolverTests: XCTestCase {
    private func resolver() -> MealSentenceResolver { MealSentenceResolver() }

    private func summary(_ sentence: String, _ r: MealSentenceResolver? = nil) -> [String] {
        (r ?? resolver()).resolve(sentence).map { item in
            guard let match = item.match else { return item.isCalorieFree ? "0:\(item.sourceText)" : "?:\(item.sourceText)" }
            let source = match.portionSource
            let grams = source.option(at: item.optionIndex).gramEquivalent * item.quantity
            return "\(match.displayName) \(Int(grams.rounded()))"
        }
    }

    func test_everydaySentences() {
        let golden: [(String, [String])] = [
            ("2 Semmeln mit Butter und ein großer Kaffee mit Milch",
             ["Weizenbrötchen 100", "Süßrahmbutter 20", "Kaffee (Getränk) mit Milch 3,5 % Fett 300"]),
            ("2 Semmeln mit Butter und Honig und Kaffee",
             ["Weizenbrötchen 100", "Süßrahmbutter 20", "Honig 24", "Kaffee (Getränk) 200"]),
            ("250g Topfen mit Honig und eine Banane", ["Magerquark 250", "Honig 12", "Banane 120"]),
            ("mittags Schnitzel mit Pommes", ["Schnitzel mit Pommes 400"]),
            ("zwei gekochte Eier und ein Toast", ["Ei 116", "Weizentoastbrot/Buttertoastbrot 25"]),
            ("10 dag Leberkäse mit Senf und einer Semmel", ["Leberkäse 100", "Senf mittelscharf 10", "Weizenbrötchen 50"]),
            ("5 Mandeln und 30 Gummibärchen", ["Mandel süß 6", "Gummibärchen 69"]),
            ("200 Topfen", ["Magerquark 200"]),
            ("Hummus mit Karotten", ["Hummus 60", "Karotte/Möhre, roh 100"]),
            ("1,5 l Wasser und grüner Tee", ["0:1,5 l Wasser", "0:grüner Tee"]),
            ("Xqzvbnw", ["?:Xqzvbnw"]),
            ("ein Big Mac", ["McDonald's Big Mac 236"]),
            ("6 Chicken McNuggets", ["McDonald's 6 Chicken McNuggets 108"]),
            ("Chicken Nuggets", ["McDonald's 6 Chicken McNuggets 109"]),
            ("20 McNuggets", ["McDonald's 6 Chicken McNuggets 360"]),
            ("200 Erdbeeren", ["Erdbeere roh 200"]),
            ("fünf Fischstäbchen", ["Fischstäbchen (Alaska-Seelachs) paniert, TK, fettfrei gebraten (Ofen) 150"]),
            ("drei Vanillekipferl", ["Vanillehörnchen/Vanillekipferl (Mürbeteig) 24"]),
            ("Kaffee ohne Milch und Zucker", ["Kaffee (Getränk) 200"]),
            ("zwei Butterbrote", ["Roggenmischbrot 90", "Süßrahmbutter 20"]),
            ("ein Käsebrot", ["Roggenmischbrot 45", "Gouda 48 % Fett i. Tr. 30"]),
            ("Big Mac Pommes Cola", ["McDonald's Big Mac 236", "Pommes Frites 150", "Cola 330"]),
            ("eine Tafel Schokolade", ["Schokolade 100"]),
            ("Apfel Banane Joghurt", ["Apfel 150", "Banane 120", "Joghurt mild, mind. 3,5 % Fett 150"]),
            ("Mozzarella mit Tomaten", ["Mozzarella mind. 45 % Fett i. Tr. 50", "Tomate roh 100"]),
            ("ein Schinkenbrot", ["Roggenmischbrot 45", "Schwein Kochschinken, Kochpökelware 25"]),
            ("ein Eis mit drei Kugeln", ["Eiskugel 150"]),
            ("ein Achtel Wein", ["Weißwein 125"]),
        ]
        let r = resolver()
        for (sentence, expected) in golden { XCTAssertEqual(summary(sentence, r), expected, sentence) }
    }

    func test_asksInsteadOfPretending() {
        let r = resolver()
        XCTAssertEqual(r.resolve("bananne").first?.confidence, .unsure)
        XCTAssertEqual(r.resolve("Suppe").first?.confidence, .unsure)
        XCTAssertEqual(r.resolve("ein Big Tasty Bacon").first?.confidence, .guessedAmount)
        XCTAssertEqual(r.resolve("2 Semmeln").first?.confidence, .sure)
    }

    func test_caloriesDecideTheAmount() {
        XCTAssertEqual(resolver().resolve("500 kcal Pizza").first?.kcal ?? 0, 500, accuracy: 2)
        XCTAssertEqual(resolver().resolve("2092 kJ Pizza").first?.kcal ?? 0, 500, accuracy: 2)
    }

    func test_alternativesStartWithTheSameKindOfFood() {
        guard case .generic(let first)? = resolver().resolve("ein Bier").first?.alternatives.first else {
            return XCTFail("no catalog alternative")
        }
        XCTAssertEqual(first.category, "drink", first.name)
    }

    func test_dietVariantsOnlyWhenNamed() {
        XCTAssertFalse(summary("Red Bull")[0].lowercased().contains("sugarfree"))
        XCTAssertTrue(summary("Cola Zero")[0].hasPrefix("Cola Zero"))
        XCTAssertTrue(summary("Cola")[0].hasPrefix("Cola 330"))
    }

    func test_usesOwnFoodAndRememberedAmount() {
        let own = FoodItem(name: "Clever Topfen 20%", caloriesPer100: 100, source: .manual)
        let unrelated = FoodItem(name: "Topfen Schokoriegel", caloriesPer100: 450, source: .manual)
        let r = resolver()
        r.updateHistory(localItems: [unrelated, own], recentIds: [own.id, unrelated.id]) { item, _ in
            item.id == own.id ? (180, "g") : nil
        }
        XCTAssertEqual(summary("Topfen", r), ["Clever Topfen 20% 180"], "own food, last amount")
        XCTAssertEqual(summary("250 g Topfen", r), ["Clever Topfen 20% 250"], "a typed amount wins")
    }

    func test_idsStayStableWhileTyping() {
        let r = resolver()
        let first = r.resolve("2 Eier und Kaffee").map(\.id)
        let longer = r.resolve("2 Eier und Kaffee, Kaffee").map(\.id)
        XCTAssertEqual(Array(longer.prefix(2)), first)
        XCTAssertEqual(Set(longer).count, 3)
    }

    func test_everydayTablePointsToRealCatalogRows() {
        let names = Set(GenericFoodCatalog.shared.all.map(\.name))
        XCTAssertEqual(EverydayFoods.catalogNames.filter { !names.contains($0) }, [])
    }
}

final class CatalogServingTests: XCTestCase {
    /// "wein" is inside "Schwein" and "Weintraube", "milch" inside "Milchschokolade".
    func test_onlyDrinksComeInAGlass() {
        let solid: Set<String> = ["meat", "fish", "sweets", "spice", "fat", "nuts", "egg"]
        let wrong = GenericFoodCatalog.shared.all.filter {
            ["Glas", "Tasse"].contains($0.defaultServingName ?? "") && solid.contains($0.category ?? "")
        }
        XCTAssertEqual(wrong.map(\.name), [])
        for name in ["Orangensaft", "Apfelsaft", "Buttermilch", "Rotwein", "Haferdrink ungesüßt"] {
            XCTAssertEqual(GenericFoodCatalog.shared.all.first { $0.name == name }?.defaultServingName, "Glas", name)
        }
    }

    func test_chocolateCakeIsNotABar() {
        let wrong = GenericFoodCatalog.shared.all.filter {
            $0.defaultServingName == "Riegel" && ($0.category != "sweets" || $0.name.contains("Speiseeis, "))
        }
        XCTAssertEqual(wrong.map(\.name), [])
        XCTAssertEqual(GenericFoodCatalog.shared.all.first { $0.name == "Vollmilchschokolade" }?.defaultServingName, "Riegel")
    }
}

@MainActor
final class SpokenMealTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    /// Noon today, so the default meal is lunch whenever the tests run.
    private var noon: Date { Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())! }

    override func setUp() async throws {
        let schema = Schema(versionedSchema: SchemaV3.self)
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    override func tearDown() async throws { container = nil }

    func test_readsBackFoodsTotalAndMeal() {
        let meal = SpokenMeal("zwei Semmeln mit Butter und ein großer Kaffee", context: context, now: noon)
        XCTAssertEqual(meal.drafts.count, 3)
        XCTAssertEqual(meal.question, "2 Stück Weizenbrötchen, 2 Portionen Süßrahmbutter und 1½ Tassen Kaffee. Zusammen 432 Kilokalorien für Mittagessen. Eintragen?")
        XCTAssertEqual(meal.totalKcal, 432, accuracy: 0.5)
    }

    func test_oneFoodHasNoTotal() {
        XCTAssertEqual(SpokenMeal("ein Big Mac", context: context, now: noon).question,
                       "1 Stück McDonald's Big Mac, 545 Kilokalorien für Mittagessen. Eintragen?")
    }

    func test_writesNothingBeforeTheConfirmation() throws {
        _ = SpokenMeal("ein Big Mac", context: context, now: noon)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LogEntry>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FoodItem>()), 0)
    }

    func test_namesTheDayAndWhatWasNotFound() {
        let meal = SpokenMeal("gestern Abend Pizza Salami und xqzvbnw", context: context, now: noon)
        XCTAssertTrue(meal.question.contains("für Abendessen gestern."), meal.question)
        XCTAssertTrue(meal.question.contains("Nicht gefunden: xqzvbnw."), meal.question)
        XCTAssertTrue(Calendar.current.isDateInYesterday(meal.drafts[0].date))
    }

    func test_saysWhenItIsNotSure() {
        let unsure = SpokenMeal("eine bananne", context: context, now: noon)
        XCTAssertTrue(unsure.question.contains("Nicht ganz sicher bei: "), unsure.question)
        let guessed = SpokenMeal("ein Big Tasty Bacon", context: context, now: noon)
        XCTAssertTrue(guessed.question.contains("Menge geschätzt bei: "), guessed.question)
        XCTAssertFalse(SpokenMeal("ein Big Mac", context: context, now: noon).question.contains("geschätzt"))
    }

    func test_namesOlderDaysByWeekday() {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -4, to: noon)!
        let name = day.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_AT")))
        let meal = SpokenMeal("am \(name) ein Big Mac", context: context, now: noon)
        XCTAssertTrue(meal.question.contains("für Mittagessen am \(name)."), meal.question)
        XCTAssertTrue(calendar.isDate(meal.drafts[0].date, inSameDayAs: day))
    }

    func test_explainsWhenThereIsNothingToLog() {
        XCTAssertTrue(SpokenMeal("ein Glas Wasser", context: context).nothingToLog.contains("keine Kalorien"))
        XCTAssertTrue(SpokenMeal("xqzvbnw", context: context).nothingToLog.contains("nicht verstanden"))
        XCTAssertTrue(SpokenMeal("", context: context).drafts.isEmpty)
    }

    func test_logsThroughTheSharedLogger() throws {
        let meal = SpokenMeal("ein Big Mac", context: context, now: noon)
        let entries = FoodLogger.logBatch(meal.drafts, context: context, healthKit: HealthKitService(), settings: nil)
        XCTAssertEqual(entries.map(\.mealType), [.lunch])
        XCTAssertEqual(entries[0].calories, 544, accuracy: 2, "McDonald's lists 544 kcal per Big Mac")
    }

    func test_importedFastFoodGetsTheRealServing() throws {
        let placeholder = [ServingOption(name: "g", gramEquivalent: 1), ServingOption(name: "Portion (100 g)", gramEquivalent: 100)]
        let old = FoodItem(name: "McDonald's Big Mac", caloriesPer100: 231, servingOptions: placeholder,
                           defaultServingIndex: 1, catalogId: "ff-mcdonalds-big-mac", source: .generic)
        context.insert(old)
        try context.save()
        for _ in 0..<2 { FoodDatabaseViewModel.upgradePlaceholderServings(context: context) }
        XCTAssertEqual(old.servingOptions.map(\.name), ["g", "Portion (100 g)", "Stück"])
        XCTAssertEqual(old.servingOptions[old.defaultServingIndex].gramEquivalent, 236)
    }
}
