import Foundation

/// What people mean by a bare everyday word. The catalog is a scientific table:
/// it has "Teigwaren eifrei, gekocht" and "Kaffeeeis", but no plain "Nudeln",
/// and a text ranker cannot know that "Käse" on bread is a slice of Gouda.
struct EverydayFood: Equatable {
    /// Exact catalog name. `EverydayFoodsTests` checks that every one exists.
    let catalogName: String
    /// Grams of one counted item ("3 Kartoffeln", "5 Mandeln").
    var piece: Double? = nil
    /// Grams when no amount is given, where the catalog default is off.
    var portion: Double? = nil
    /// Goes on bread or into a drink, so it repeats with the slices.
    var isSpread = false
}

enum EverydayFoods {
    /// Zero-calorie drinks: understood, but there is nothing to log.
    private static let calorieFree: Set<String> = Set([
        "wasser", "mineralwasser", "leitungswasser", "sprudel", "soda", "sodawasser", "tee", "grüntee", "schwarztee",
        "kräutertee", "früchtetee", "pfefferminztee", "kamillentee", "süßstoff",
    ].map(key))

    static func isCalorieFree(_ food: String) -> Bool {
        let tokens = FoodTextNormalizer.tokens(food)
        guard let last = tokens.last else { return false }
        // "stilles Wasser", "grüner Tee"; but not "Eistee" or "Wassermelone".
        return calorieFree.contains(FoodTextNormalizer.matchKey(last)) && tokens.count <= 2
    }

    /// Every catalog row the table relies on.
    static var catalogNames: Set<String> { Set(table.values.map(\.catalogName)) }

    static func lookup(_ food: String) -> EverydayFood? { table[key(food)] }

    /// Nearest everyday word for a typo ("joghurd"). Callers mark it as unsure.
    static func closest(_ food: String) -> EverydayFood? {
        let typed = key(food)
        guard typed.count >= 4 else { return nil }
        let limit = typed.count >= 8 ? 2 : 1
        return table.keys
            .filter { abs($0.count - typed.count) <= limit && $0.count >= 4 }
            .map { ($0, FuzzyMatch.distance(typed, $0, limit: limit)) }
            .filter { $0.1 <= limit }
            .min { ($0.1, $0.0) < ($1.1, $1.0) }
            .flatMap { table[$0.0] }
    }

    /// Same folding as the food search, so "Semmeln", "Brötchen" and "Topfen"/"Quark" share a key.
    static func key(_ word: String) -> String { FoodTextNormalizer.matchKey(word) }

    private static let table: [String: EverydayFood] = {
        var map: [String: EverydayFood] = [:]
        func add(_ words: String, _ name: String, piece: Double? = nil, portion: Double? = nil, spread: Bool = false) {
            for word in words.split(separator: ",") {
                map[key(String(word))] = EverydayFood(catalogName: name, piece: piece, portion: portion, isSpread: spread)
            }
        }
        // Bread
        add("Semmel,Brötchen,Kaisersemmel,Weckerl,Weckerln,Weckle,Schrippe,Handsemmel", "Weizenbrötchen")
        add("Vollkornsemmel,Vollkornweckerl,Kornspitz,Vollkornbrötchen", "Vollkornbrötchen")
        add("Brot,Mischbrot,Bauernbrot,Hausbrot", "Roggenmischbrot")
        add("Schwarzbrot", "Roggenbrot")
        add("Knäckebrot,Knäcke", "Roggenvollkornknäckebrot", piece: 10, portion: 10)
        add("Weißbrot", "Weizenbrot/Weißbrot")
        add("Toast,Toastbrot,Toasts,Buttertoast", "Weizentoastbrot/Buttertoastbrot")
        add("Breze,Brezel,Brezen,Laugenbreze", "Laugenbrezel")
        add("Croissant,Croissants,Buttercroissant", "BILLA Croissant", piece: 60, portion: 60)
        // Spreads and toppings
        add("Butter", "Süßrahmbutter", spread: true)
        add("Margarine", "Rapsölmargarine Vollfett, angereichert mit Vitaminen", spread: true)
        add("Marmelade,Konfitüre,Marillenmarmelade,Erdbeermarmelade", "Konfitüre extra", spread: true)
        add("Honig", "Honig", spread: true)
        add("Nutella", "Nutella", spread: true)
        add("Nussnougatcreme,Nougatcreme", "Nuss-Nougat-Creme", portion: 15, spread: true)
        add("Erdnussbutter,Erdnussmus,Peanutbutter", "Erdnussbutter/Erdnusscreme", portion: 15, spread: true)
        add("Frischkäse,Philadelphia", "Clever Frischkäse Natur", portion: 20, spread: true)
        add("Käse,Käsescheibe,Gouda", "Gouda 48 % Fett i. Tr.", spread: true)
        add("Emmentaler", "Emmentaler mind. 45 % Fett i. Tr.", spread: true)
        add("Edamer", "Edamer mind. 45 % Fett i. Tr.", spread: true)
        add("Mozzarella", "Mozzarella mind. 45 % Fett i. Tr.", piece: 125)
        add("Feta,Schafkäse", "Feta mind. 45 % Fett i. Tr.", portion: 50)
        add("Parmesan", "Parmesan mind. 30 % Fett i. Tr.")
        add("Camembert", "Camembert mind. 50 % Fett i. Tr.")
        add("Schinken,Kochschinken,Beinschinken,Toastschinken", "Schwein Kochschinken, Kochpökelware", spread: true)
        add("Salami", "Salami", spread: true)
        add("Wurst,Extrawurst,Fleischwurst", "Lyoner/Lyoner Wurst", spread: true)
        add("Speck", "Schwein Speck (Rückenspeck) Rohpökelware, geräuchert", spread: true)
        add("Leberkäse,Leberkäs", "Leberkäse", piece: 100, portion: 100)
        // Eggs and dairy
        add("Ei,Eier,Eiern,Hühnerei,Hühnereier,Frühstücksei", "Ei")
        add("Rührei,Rühreier", "Rührei")
        add("Spiegelei,Spiegeleier", "Spiegelei")
        add("Eiklar,Eiweiß", "Hühnerei Eiklar, roh", piece: 33, portion: 33)
        add("Milch,Vollmilch,Kuhmilch", "NÖM Vollmilch 3.5%")
        add("Milch 3.5%", "NÖM Vollmilch 3.5%")
        add("Milch 1.5%,Halbfettmilch,Leichtmilch", "Milch fettarm, frisch, 1,5 % Fett, pasteurisiert")
        add("Hafermilch,Haferdrink", "Alpro Haferdrink Original")
        add("Joghurt,Naturjoghurt,Jogurt", "Joghurt mild, mind. 3,5 % Fett")
        add("Topfen,Quark,Magertopfen,Magerquark", "Magerquark")
        add("Sahne,Obers,Schlagobers,Schlagsahne", "Schlagsahne mind. 30 % Fett")
        add("Sauerrahm", "Sauerrahm/Saure Sahne, ≥ 10 % Fett", portion: 30)
        // Sides
        add("Nudeln,Nudel,Pasta,Spaghetti,Penne,Makkaroni,Fusilli", "Teigwaren eifrei, gekocht")
        add("Reis,Basmatireis,Jasminreis", "Reis, gekocht")
        add("Kartoffel,Kartoffeln,Erdäpfel,Salzkartoffel,Salzkartoffeln", "Kartoffel geschält, gekocht", piece: 80)
        add("Pommes", "Pommes Frites")
        add("Knödel", "Semmelknödel")
        add("Couscous", "Couscous (Hartweizen) gekocht", portion: 180)
        add("Quinoa", "Quinoa weiß, gekocht", portion: 180)
        add("Linsen,Linse", "Linse reif, gekocht", portion: 150)
        add("Kichererbsen,Kichererbse", "Kichererbse reif, gekocht")
        add("Mais", "Mais gekocht", portion: 100)
        add("Haferflocken,Oats", "Haferflocken")
        add("Müsli", "Müslimischung mit Trockenfrüchten, ungesüßt")
        // Vegetables
        add("Tomate,Tomaten,Paradeiser", "Tomate roh", piece: 80)
        add("Gurke,Salatgurke", "Gurke roh", piece: 350)
        add("Paprika", "Gemüsepaprika rot, roh", piece: 150)
        add("Karotte,Karotten,Möhre,Möhren", "Karotte/Möhre, roh", piece: 70)
        add("Zwiebel,Zwiebeln", "Speisezwiebel roh", piece: 80, portion: 30)
        add("Salat,Blattsalat,Grüner Salat,Kopfsalat", "Kopfsalat roh")
        add("Champignons,Champignon,Pilze", "Champignon roh", piece: 15)
        add("Spinat", "Spinat gekocht")
        add("Avocado,Avocados", "Avocado roh")
        add("Schnittlauch", "Schnittlauch roh", portion: 5)
        // Fruit, counted by the piece
        add("Orange,Orangen", "Orange roh")
        add("Mandarine,Mandarinen", "Mandarine roh")
        add("Birne,Birnen", "Birne roh")
        add("Kiwi,Kiwis", "Kiwi roh")
        add("Erdbeere,Erdbeeren", "Erdbeere roh", piece: 15)
        add("Himbeere,Himbeeren", "Himbeere roh", piece: 4)
        add("Heidelbeere,Heidelbeeren,Blaubeere,Blaubeeren", "Heidelbeere roh", piece: 1.5)
        add("Weintraube,Weintrauben,Traube,Trauben", "Weintraube roh", piece: 5)
        add("Beeren,Beerenmix", "Beerenmischung mit Sauerkirschen, ungesüßt, roh")
        add("Kirsche,Kirschen", "Süßkirsche roh", piece: 8)
        add("Dattel,Datteln", "Dattel getrocknet", piece: 8)
        // Meat and fish, as eaten
        add("Hendl,Huhn,Hähnchen,Hühnchen,Hühnerbrust,Hähnchenfilet,Hühnerfilet", "Hähnchenbrust")
        add("Grillhendl,Grillhähnchen,Brathendl,Brathähnchen", "Hähnchen ganz, entbeint, mit Haut, gegrillt", portion: 250)
        add("Pute,Putenbrust,Truthahn,Putenfleisch", "Pute Brust, ohne Haut, gebraten ohne Fett (Pfanne)")
        add("Schnitzel", "Wiener Schnitzel")
        add("Lachs,Lachsfilet", "Lachs gegrillt")
        add("Thunfisch", "Thunfisch im eigenen Saft, Konserve, abgetropft")
        add("Frankfurter,Würstchen,Würstel,Würstl,Wiener", "Wiener Würstchen", piece: 50, portion: 100)
        add("Debreziner", "Debreziner Würstchen", piece: 60, portion: 120)
        add("Käsekrainer", "Käsekrainer/Käsewürstchen", piece: 120, portion: 120)
        add("Fischstäbchen", "Fischstäbchen (Alaska-Seelachs) paniert, TK, fettfrei gebraten (Ofen)", piece: 30, portion: 150)
        add("Garnele,Garnelen,Shrimp,Shrimps", "Garnele/Granat/Krabbe, gekocht", piece: 10, portion: 100)
        add("Cevapcici,Ćevapčići", "S-BUDGET Cevapcici", piece: 20, portion: 150)
        // Meals
        add("Falafel,Falafeln", "Falafel", piece: 25, portion: 150)
        add("Krokette,Kroketten,Kartoffelkroketten", "Kartoffelkroketten TK, gebacken", piece: 30, portion: 150)
        add("Proteinshake,Eiweißshake,Protein Shake", "Protein Shake mit Wasser")
        add("Proteinshake mit Milch,Eiweißshake mit Milch", "Protein Shake mit Milch")
        add("Kebap,Kebab,Döner", "Döner Kebab")
        add("Chicken McNuggets,McNuggets,Chicken Nuggets,Nuggets", "McDonald's 6 Chicken McNuggets", piece: 18, portion: 109)
        add("Burger", "Hamburger")
        add("Pizza", "Pizza Margherita")
        add("Palatschinke,Palatschinken", "Palatschinken mit Marmelade")
        add("Krapfen,Faschingskrapfen", "Berliner/Pfannkuchen/Krapfen (Hefeteig) frittiert, gefüllt mit Konfitüre", piece: 70, portion: 70)
        add("Sachertorte", "Sachertorte (Rührmasse)", piece: 120, portion: 120)
        add("Whey,Proteinpulver,Eiweißpulver", "Sportness Proteinpulver Whey Vanille Geschmack")
        // Nuts and sweets
        add("Nüsse,Nuss,Walnuss,Walnüsse", "Walnuss", piece: 4)
        add("Mandel,Mandeln", "Mandel süß", piece: 1.2)
        add("Haselnuss,Haselnüsse", "Haselnuss", piece: 1.3)
        add("Cashew,Cashews,Cashewkerne", "Cashewkern", piece: 1.5)
        add("Erdnuss,Erdnüsse", "Erdnuss geröstet, gesalzen", piece: 1)
        add("Gummibärchen,Gummibärli", "Gummibärchen", piece: 2.3)
        add("Kekse,Keks", "Kekse/Plätzchen (Vollkornmürbeteig)", piece: 10, portion: 30)
        add("Butterkeks,Butterkekse", "Butterkekse/Butterplätzchen (Mürbeteig)", piece: 5, portion: 25)
        add("Vanillekipferl,Vanillekipferln", "Vanillehörnchen/Vanillekipferl (Mürbeteig)", piece: 8, portion: 30)
        add("Weihnachtskekse,Weihnachtskeks,Plätzchen", "Kekse/Plätzchen (Vollkornmürbeteig)", piece: 10, portion: 30)
        add("Lebkuchen", "Nürnberger Lebkuchen", piece: 40, portion: 40)
        add("Schoko,Schokolade", "Schokolade")
        add("Eis", "Eiskugel")
        // Fats, sauces, sugar
        add("Öl,Rapsöl,Speiseöl", "Rapsöl/Rüböl")
        add("Ketchup", "Tomatenketchup", portion: 15)
        add("Senf", "Senf mittelscharf", portion: 10)
        add("Mayo,Mayonnaise,Majo", "Mayonnaise (Fertigprodukt)", portion: 15)
        add("Zucker", "Zucker weiß (Raffinadezucker/Weißzucker)", piece: 3)
        // Drinks
        add("Kaffee,Filterkaffee,Verlängerter,Americano", "Kaffee (Getränk)")
        add("Melange", "Cappuccino")
        add("Latte", "Latte Macchiato")
        add("Bier,Pils,Märzen,Helles", "Bier Pils")
        add("Wein", "Weißwein")
        add("Saft", "Orangensaft")
        return map
    }()
}
