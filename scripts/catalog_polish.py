"""Post-build polish for GenericFoods.json rows.

Runs after merge + dedup in build_generic_foods.py (both --bls and
--refresh-curated), so it is idempotent and safe to re-run:

* infer a category for curated rows that have none (drives the emoji fallback),
* fill a missing macro with 0 when the other macros already explain the kcal
  (BLS leaves trace values empty: orange juice fat, beer fat, dried fruit fat),
* shorten long official names for display and keep the original as a search
  alias, so "Hirtenkäse" or "Sahnepulver" still find the row.
"""
import re

# --- 1. Category inference -------------------------------------------------

# First match wins; checked against the lowercased name. Order matters:
# specific product words before broad ones ("Proteinriegel" before "Riegel").
CATEGORY_RULES = [
    ("supplement", ["whey", "protein pulver", "proteinpulver", "isolate", "casein", "kreatin", "creatine",
                    "bcaa", "eaa", "pre-workout", "booster", "vitamin", "magnesium", "omega"]),
    ("drink", ["drink", "getränk", "saft", "limo", "cola", "eistee", "tee ", "kaffee", "latte", "cappuccino",
               "espresso", "smoothie", "shake", "bier", "wein", "spritz", "hugo", "gin", "wodka", "energy",
               "red bull", "monster", "capri", "almdudler", "wasser", "nektar", "bubble tea", "kakao trinkfertig",
               "milchmischgetränk", "tonic", "barista", "trinkmahlzeit", "eiskaffee", "frappuccino", "mojito", "cocktail", "sirup"]),
    ("dish", ["döner", "dürüm", "pizza", "burger", "wrap", "bowl", "sushi", "curry", "kebab", "falafel",
              "pommes", "schnitzel", "lasagne", "spaghetti", "bolognese", "risotto", "gulasch", "suppe",
              "eintopf", "auflauf", "nuggets", "hot dog", "sandwich", "toast", "baguette", "bagel", "taco",
              "burrito", "quesadilla", "ramen", "pho", "pad thai", "nudelbox", "poke", "salat mit", "menü",
              "leberkäs", "krainer", "bratwurst", "currywurst", "fischbrötchen", "brötchen mit", "semmel mit",
              "knödel", "schmarrn", "strudel", "gnocchi", "tortellini", "ravioli", "kaiserschmarrn", "fries",
              "onion rings", "sticks", "frühlingsrolle", "dim sum", "dumpling", "gyoza", "chili con carne",
              "big mac", "whopper", "mcchicken", "chicken", "box", "spareribs", "gyros", "calzone", "penne", "mac and cheese", " roll", "bao", "samosa", "caprese", "shakshuka", "antipasti", "bruschetta", "frikadelle", "klopse", "sauerbraten", "maultaschen", "chili", "backhendl", "cordon bleu", "nasi", "bami", "paella", "moussaka", "börek", "pierogi", "flammkuchen", "quiche", "tarte flambée", "sundae", "mcsundae", "tasty", "fertiggericht"]),
    ("sweets", ["schoko", "riegel", "keks", "kekse", "cookie", "waffel", "gummi", "bonbon", "praline", "kuchen",
                "torte", "muffin", "donut", "croissant", "eis ", "eiscreme", "pudding", "dessert", "nutella",
                "aufstrich süß", "marmelade", "konfitüre", "honig", "zucker", "chips", "popcorn", "snack",
                "manner", "mozartkugel", "tiramisu", "brownie", "crêpe", "pancake", "churros", "cracker", "flips", "marzipan", "mousse", "cremix", "glückskäfer", "cheese balls", "gugelhupf", "linzer", "schnitte", "kipferl süß", "lebkuchen", "stollen", "baiser", "gebäck"]),
    ("dairy", ["joghurt", "jogurt", "skyr", "quark", "topfen", "milch", "kefir", "buttermilch", "sahne",
               "obers", "rahm", "käse", "kaese", "mozzarella", "feta", "gouda", "emmentaler", "frischkäse",
               "hüttenkäse", "cottage", "butter", "ayran", "alpro", "oatly", "haferdrink", "sojadrink", "grana", "parmigiano", "parmesan", "edamer", "crème fraîche", "creme fraiche", "mascarpone", "camembert", "brie", "liptauer", "ricotta", "burrata", "halloumi", "bergkäse", "tilsiter", "schmelzkäse"]),
    ("meat", ["schinken", "salami", "wurst", "speck", "hähnchen", "huhn", "pute", "rind", "schwein", "lamm",
              "kalb", "hack", "faschiert", "steak", "filet", "fleisch", "kebap", "cevapcici", "frankfurter", "cabanossi", "debreziner", "kabanos", "chorizo", "mortadella", "pastrami", "bacon", "würstel", "selchfleisch", "kassler", "kasseler", "hendl", "salame", "prosciutto"]),
    ("fish", ["lachs", "thunfisch", "fisch", "garnele", "shrimp", "forelle", "hering", "makrele", "sardine",
              "kabeljau", "seelachs", "surimi", "matjes"]),
    ("grain", ["brot", "semmel", "weckerl", "kipferl", "brezel", "breze", "nudel", "pasta", "reis", "müsli",
               "muesli", "granola", "haferflocken", "flocken", "cornflakes", "cereal", "porridge", "couscous",
               "bulgur", "quinoa", "mehl", "zwieback", "knäcke", "tortilla", "wrap-tortilla", "toastbrot", "stangerl", "blätterteig", "teig", "oats", "grieß", "polenta", "brösel", "semmelbrösel", "baguette", "fusilli", "makkaroni", "fleckerl", "hörnchen", "grissini", "kornspitz", "striezel", "frittaten", "hirse", "grünkern", "loab", "roggen"]),
    ("legume", ["tofu", "tempeh", "linsen", "bohnen", "kichererbsen", "erbsen", "edamame", "hummus", "soja"]),
    ("nuts", ["nuss", "nüsse", "mandel", "cashew", "erdnuss", "pistazie", "walnuss", "haselnuss", "kerne",
              "samen", "studentenfutter", "student", "nussmus", "erdnussbutter", "kokos", "mohn"]),
    ("fruit", ["apfel", "banane", "beere", "erdbeer", "orange", "mango", "ananas", "traube", "kirsche",
               "obst", "frucht", "fruchtsnack", "açaí", "acai", "kiwi", "melone", "pfirsich", "marille", "birne", "zwetsch", "pflaume", "datteln", "feige", "rosinen", "aprikose", "himbeer", "heidelbeer", "zitrone", "limette", "granatapfel"]),
    ("vegetable", ["gemüse", "salat", "tomate", "paradeiser", "gurke", "karotte", "paprika", "brokkoli",
                   "spinat", "zucchini", "kartoffel", "erdäpfel", "zwiebel", "mais", "pilz", "champignon", "oliven", "knoblauch", "schnittlauch", "kraut", "letscho", "kroketten", "maroni", "gartenmischung"]),
    ("sauce", ["sauce", "soße", "ketchup", "mayo", "senf", "dressing", "pesto", "dip", "aioli", "sriracha", "sugo", "essig", "guacamole", "salsa", "tzatziki", "kren", "relish", "chutney", "sojasauce"]),
    ("fat", ["öl ", "olivenöl", "rapsöl", "margarine", "ghee", "kokosöl"]),
    ("egg", ["ei ", "eier", "omelett", "rührei", "spiegelei"]),
]


def infer_category(name):
    n = f" {name.lower()} "
    for category, words in CATEGORY_RULES:
        if any(w in n for w in words):
            return category
    return None


# --- 2. Missing macros -----------------------------------------------------

MACROS = ("protein", "carbs", "fat")


def fill_trace_macros(food):
    """A single missing macro becomes 0 when the other two (plus alcohol for
    drinks) already account for the kcal; otherwise it stays unknown."""
    missing = [m for m in MACROS if food.get(m) is None]
    if not missing or len(missing) == 3:
        return False
    known = sum((food.get(m) or 0) * (9 if m == "fat" else 4) for m in MACROS)
    kcal = food["kcal"]
    # Alcohol (7 kcal/g) and fibre explain the gap for beer/wine, so accept
    # those when the row is a drink; anything else must already add up.
    tolerance = 0.5 if food.get("category") == "drink" else 0.15
    if kcal > 0 and known <= kcal * (1 + tolerance) and (kcal - known) <= max(25, kcal * tolerance) * (3 if food.get("category") == "drink" else 1):
        for m in missing:
            food[m] = 0.0
        return True
    return False


# --- 3. Display names ------------------------------------------------------

# Applied in order to names longer than SHORTEN_FROM characters.
NAME_RULES = [
    (r"\bgebraten ohne Fett\b", "fettfrei gebraten"),
    (r"\bgeschmort ohne Fett\b", "fettfrei geschmort"),
    (r"\bgegrillt ohne Fett\b", "fettfrei gegrillt"),
    (r"mind\. ([\d,]+) % bis max\. ([\d,]+) % Fett", r"\1–\2 % Fett"),
    (r"mind\. ([\d,]+) % Fett i\. ?Tr\.", r"\1 % F. i. Tr."),
    (r"max\. ([\d,]+) % Fett", r"≤ \1 % Fett"),
    (r"mind\. ([\d,]+) % Fett", r"≥ \1 % Fett"),
    (r"\btiefgefroren\b", "TK"),
    (r", angereichert mit Vitaminen, Calcium und Jod", ", angereichert"),
    (r"\bmit Zucker und Süßungsmitteln\b", "mit Zucker & Süßstoff"),
    (r"\bund Süßungsmitteln\b", "& Süßstoff"),
    (r"\bmit Süßungsmitteln\b", "mit Süßstoff"),
    (r"\bmit Fruchtzubereitung\b", "mit Frucht"),
    (r"\b(\w+) Fleisch, (mit|ohne) Haut\b", r"\1 \2 Haut"),
    (r"\bdiverse Sorten\b", "versch. Sorten"),
    # Pack sizes on branded rows: "…, 400 g", "… (350 g)", "… 14 Stück à ca. 18g".
    (r",? \(?\d+(?:[.,]\d+)? ?(?:g|kg|ml|l)\)?$", ""),
    (r",? \d+ Stück à ca\. ?\d+ ?g$", ""),
]
SHORTEN_FROM = 34


def short_name(name):
    if len(name) <= SHORTEN_FROM:
        return name
    out = name
    for pattern, repl in NAME_RULES:
        out = re.sub(pattern, repl, out)
    out = re.sub(r"\s{2,}", " ", out).strip(" ,")
    return out


def polish(foods, match_key):
    """Mutates and returns `foods`. A shortened name is only applied when its
    match key stays unique, so dedup guarantees still hold."""
    stats = {"category": 0, "macros": 0, "names": 0, "name_collisions": 0}
    for f in foods:
        if not f.get("category"):
            cat = infer_category(f["name"])
            if cat:
                f["category"] = cat
                stats["category"] += 1
        if fill_trace_macros(f):
            stats["macros"] += 1

    keys = {match_key(f["name"]) for f in foods}
    for f in foods:
        original = f["name"]
        new = short_name(original)
        if len(new) > len(original) - 3 or len(new) < 3:
            continue
        old_key, new_key = match_key(original), match_key(new)
        if new_key != old_key and new_key in keys:
            stats["name_collisions"] += 1
            continue
        keys.discard(old_key)
        keys.add(new_key)
        f["name"] = new
        aliases = f.get("searchAliases") or []
        if original not in aliases:
            aliases.append(original)
        f["searchAliases"] = aliases
        stats["names"] += 1
    print("polish: inferred {category} categories, filled {macros} trace macros, "
          "shortened {names} names ({name_collisions} kept long to stay unique)".format(**stats))
    return foods
