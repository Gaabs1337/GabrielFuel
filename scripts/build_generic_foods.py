#!/usr/bin/env python3
"""Build GenericFoods.json for GabrielFuel.

Merges the hand-curated core (generic_foods_core.csv) with a curated subset of
the Bundeslebensmittelschlüssel (BLS) 4.0 spreadsheet.

Usage:
    # Validate committed CSV sources without rewriting the bundled JSON:
    python3 scripts/build_generic_foods.py --self-test

    # Refresh only committed CSV-backed rows while preserving BLS rows:
    python3 scripts/build_generic_foods.py --refresh-curated

    # Full build from the BLS 4.0 "Daten" xlsx (CC BY 4.0, Max-Rubner-Institut;
    # NOT committed — see README). Curation is rule-based by BLS food group:
    python3 scripts/build_generic_foods.py --bls /path/to/BLS_4_0_Daten_2025_DE.xlsx

Output: GabrielFuel/GabrielFuel/Resources/GenericFoods.json

Attribution required by CC BY 4.0:
    Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0
    – Deutsche Nährstoffdatenbank. Karlsruhe.
"""
import argparse, csv, json, os, sys
from catalog_polish import polish

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(REPO, "GabrielFuel/GabrielFuel/Resources/GenericFoods.json")
CORE = os.path.join(REPO, "scripts/generic_foods_core.csv")
DISHES = os.path.join(REPO, "scripts/dishes_zeitgeist.csv")  # curated contemporary dishes
FASTFOOD = os.path.join(REPO, "scripts/fastfood_brands.csv")  # official fast-food chain items
BRANDS = os.path.join(REPO, "scripts/brands_dach.csv")        # packaged DACH brand products

# --- BLS 4.0 "Daten" column headers (exact match against the workbook header row) ---
COL = {
    "id":      "BLS Code",
    "name":    "Lebensmittelbezeichnung",
    "kcal":    "ENERCC Energie (Kilokalorien) [kcal/100g]",
    "protein": "PROT625 Protein (Nx6,25) [g/100g]",
    "fat":     "FAT Fett [g/100g]",
    "carbs":   "CHO Kohlenhydrate, verfügbar [g/100g]",
    "fiber":   "FIBT Ballaststoffe, gesamt [g/100g]",
    "sugar":   "SUGAR Zucker (Mono- und Disaccharide), gesamt [g/100g]",
    "salt":    "NACL Salz (Natriumchlorid) [g/100g]",
}

# BLS food groups (first char of the BLS Code). We INCLUDE generic whole/everyday
# foods and EXCLUDE the noise groups: U = granular lab-grade meat-cut variants,
# X = broths/ready meals, Y = composite dishes/desserts.
GROUP_CATEGORY = {
    "B": "grain",      # Brot / breads
    "C": "grain",      # Getreide / cereals & grains
    "D": "grain",      # Backwaren / baked goods
    "E": "grain",      # Teigwaren / pasta
    "F": "fruit",      # Obst / fruit
    "G": "vegetable",  # Gemüse / vegetables
    "H": "legume",     # Hülsenfrüchte / legumes, tofu, sprouts
    "K": "grain",      # Kartoffeln & Stärke / potatoes & starch
    "M": "dairy",      # Milch & Käse / dairy & cheese
    "N": "drink",      # Getränke / non-alcoholic drinks
    "P": "drink",      # Alkoholische Getränke / alcohol
    "Q": "fat",        # Öle & Fette / oils & fats
    "R": "spice",      # Salz & Gewürze / salt & spices
    "S": "sweets",     # Zucker, Honig, Süßwaren / sugar & sweets
    "T": "fish",       # Fisch / fish
    "V": "meat",       # Fleisch / meat
    "W": "meat",       # Wurst / sausage & cold cuts
}
EXCLUDE_GROUPS = set("UXY")

# Per-category fallback serving for foods no keyword rule matches — so EVERY food
# opens at a sensible named portion instead of a useless raw 100 g.
CATEGORY_DEFAULT_SERVING = {
    "fruit":     ("Portion", 120),
    "vegetable": ("Portion", 100),
    "grain":     ("Portion", 60),
    "legume":    ("Portion", 100),
    "dairy":     ("Portion", 150),
    "meat":      ("Portion", 125),
    "fish":      ("Portion", 125),
    "drink":     ("Glas", 200),
    "sweets":    ("Portion", 30),
    "fat":       ("EL", 10),
    "spice":     ("Prise", 2),
    "egg":       ("Stück", 58),
}

# Keyword → (serving name, grams). Matched as SUBSTRINGS against the normalized
# (umlaut-folded, lowercased) German name; FIRST match wins, so order specific →
# general. Keywords are written in folded form (ä→ae, ö→oe, ü→ue, ß→ss).
SERVING_RULES = [
    # cooked vs raw staples (two keywords, most specific first)
    (("reis", "gekocht"), "Portion", 180), (("reis", "roh"), "Portion", 60),
    (("nudeln", "gekocht"), "Portion", 200), (("nudeln", "roh"), "Portion", 75),
    (("teigwaren", "gekocht"), "Portion", 200), (("teigwaren", "roh"), "Portion", 75),
    (("kartoffel", "gekocht"), "Portion", 200),
    # drinks before fruit (so "apfelsaft" → Glas, not Stück)
    (("saft",), "Glas", 200), (("smoothie",), "Glas", 250), (("limonade",), "Glas", 250),
    (("cola",), "Glas", 250), (("bier",), "Glas", 330), (("wein",), "Glas", 150),
    (("kaffee",), "Tasse", 200), (("tee",), "Tasse", 200), (("milch",), "Glas", 200),
    # breads / baked (specific before "brot")
    (("knaecke",), "Scheibe", 10), (("zwieback",), "Stück", 8), (("toast",), "Scheibe", 25),
    (("broetchen",), "Stück", 50), (("semmel",), "Stück", 50), (("baguette",), "Stück", 50),
    (("croissant",), "Stück", 50), (("brezel",), "Stück", 80), (("brot",), "Scheibe", 45),
    # cereals / flour / grains
    (("haferflocken",), "Portion", 50), (("muesli",), "Portion", 60),
    (("cornflakes",), "Portion", 30), (("mehl",), "EL", 15),
    (("reis",), "Portion", 60), (("nudeln",), "Portion", 75), (("teigwaren",), "Portion", 75),
    (("kartoffel",), "Stück", 120),
    # fruit (granatapfel/apfelsine before apfel)
    (("granatapfel",), "Stück", 250), (("apfelsine",), "Stück", 180), (("ananas",), "Scheibe", 80),
    (("banane",), "Stück", 120), (("apfel",), "Stück", 150), (("birne",), "Stück", 170),
    (("orange",), "Stück", 180), (("mandarine",), "Stück", 70), (("clementine",), "Stück", 70),
    (("kiwi",), "Stück", 75), (("pfirsich",), "Stück", 150), (("nektarine",), "Stück", 140),
    (("pflaume",), "Stück", 35), (("aprikose",), "Stück", 40), (("kirsche",), "Handvoll", 100),
    (("erdbeere",), "Handvoll", 120), (("heidelbeere",), "Handvoll", 80),
    (("blaubeere",), "Handvoll", 80), (("himbeere",), "Handvoll", 60),
    (("brombeere",), "Handvoll", 60), (("weintraube",), "Handvoll", 80), (("traube",), "Handvoll", 80),
    (("zitrone",), "Stück", 90), (("grapefruit",), "Stück", 250), (("mango",), "Stück", 200),
    (("wassermelone",), "Stück", 200), (("melone",), "Stück", 200), (("avocado",), "Stück", 150),
    (("feige",), "Stück", 50), (("dattel",), "Stück", 8),
    # dairy / eggs
    (("huehnerei",), "Stück", 58), (("joghurt",), "Becher", 150), (("skyr",), "Becher", 150),
    (("quark",), "Portion", 100), (("frischkaese",), "EL", 30), (("kaese",), "Scheibe", 30),
    # cheeses named by variety (no "käse" in the name) → a slice, not the dairy default
    (("gouda",), "Scheibe", 30), (("edamer",), "Scheibe", 30), (("emmentaler",), "Scheibe", 30),
    (("tilsiter",), "Scheibe", 30), (("bergkaese",), "Scheibe", 30), (("appenzeller",), "Scheibe", 30),
    (("cheddar",), "Scheibe", 30), (("gorgonzola",), "Scheibe", 30), (("edelpilz",), "Scheibe", 30),
    (("camembert",), "Stück", 30), (("brie",), "Stück", 30), (("mozzarella",), "Portion", 50),
    (("feta",), "Portion", 30), (("parmesan",), "EL", 10), (("harzer",), "Stück", 25),
    (("raclette",), "Scheibe", 30), (("maasdamer",), "Scheibe", 30), (("butterkaese",), "Scheibe", 30),
    (("butter",), "Portion", 10), (("sahne",), "EL", 15), (("schmand",), "EL", 30),
    # meat / fish / cold cuts
    (("schnitzel",), "Stück", 150), (("salami",), "Scheibe", 15), (("schinken",), "Scheibe", 25),
    (("speck",), "Scheibe", 15), (("wurst",), "Scheibe", 25), (("aufschnitt",), "Scheibe", 25),
    (("haehnchen",), "Portion", 150), (("haehnchenbrust",), "Portion", 150),
    (("lachs",), "Portion", 125), (("thunfisch",), "Portion", 125), (("garnele",), "Portion", 80),
    # nuts / fats
    (("mandel",), "Handvoll", 25), (("walnuss",), "Handvoll", 25), (("haselnuss",), "Handvoll", 25),
    (("cashew",), "Handvoll", 25), (("erdnuss",), "Handvoll", 25), (("nuesse",), "Handvoll", 25),
    (("oel",), "EL", 10), (("essig",), "EL", 15),
    # sweets / spreads
    (("schokolade",), "Riegel", 25), (("honig",), "TL", 12), (("marmelade",), "TL", 15),
    (("konfituere",), "TL", 15), (("zucker",), "TL", 5),
]

def num(v):
    if v is None or str(v).strip() in ("", "-"): return None
    try: return float(str(v).replace(",", "."))
    except ValueError: return None

# --- match-key MUST mirror FoodTextNormalizer.matchKey (Swift) so the in-app
#     uniqueness assertion + search-dedup align with what we ship. ---
def normalize(s):
    s = s.lower().replace("ä", "ae").replace("ö", "oe").replace("ü", "ue").replace("ß", "ss")
    cleaned = "".join(ch if ch.isalnum() else " " for ch in s)
    return " ".join(cleaned.split())

def match_key(s):
    n = normalize(s)
    if n == "aepfel": return "apfel"
    for suf in ("en", "n", "e", "s"):
        if len(n) > len(suf) + 2 and n.endswith(suf):
            return n[:-len(suf)]
    return n

DRINK_VESSELS = ("Glas", "Tasse")
# Dairy words that mark something you eat or stir in, not a glass of milk.
SOLID_DAIRY = ("kaese", "joghurt", "quark", "pulver", "pudding", "dessert", "aufstrich", "butter ")

def is_drinkable(n, category, kcal):
    """Only drinks and milk come in a glass or cup. The keyword rules match
    substrings, so "wein" also hits "schWEIN" and "WEINtraube", "milch" hits
    "MILCHschokolade" and "tee" hits "TEEwurst"."""
    if category == "drink":
        return True
    # Juices sit in the fruit and vegetable groups.
    if any(w.endswith(("saft", "nektar", "schorle", "smoothie")) for w in n.split()[:2]) and not any(k in n for k in ("konzentrat", "dicksaft")):
        return True
    return category == "dairy" and (kcal or 0) <= 110 and not any(k in n for k in SOLID_DAIRY)

def assign_serving(name, category, kcal=None):
    """Pick a natural default serving: first matching keyword rule, else the
    category fallback, else None (→ plain 100 g/ml base)."""
    n = normalize(name)
    drinkable = is_drinkable(n, category, kcal)
    # Plant drinks sit in the food group of their crop ("Haferdrink" = grain).
    if "drink" in n.split()[0] and (kcal or 0) <= 110:
        return "Glas", 200
    if category == "drink" and ("likoer" in n or n.startswith("brand ")):
        return "Glas", 40
    if n.startswith("speiseeis") or n == "schokoladeneis":
        return "Kugel", 50
    if "pudding" in n and "zubereitet" in n:
        return "Portion", 150
    if "glasur fuer" in n:
        return "EL", 15
    # A syrup, not the fruit in its name.
    if "dicksaft" in n:
        return "EL", 15
    for needs, sname, grams in SERVING_RULES:
        # A teaspoon fits honey itself, not "Honigkuchen" or "Honiggurke".
        if "honig" in needs and category != "sweets":
            continue
        # A bar of chocolate, not "Schokoladentorte", "Speiseeis" or "Puddingpulver".
        if "schokolade" in needs and (category != "sweets" or "speiseeis" in n or "schokoladeneis" in n or "pulver" in n):
            continue
        if all(k in n for k in needs) and (sname in DRINK_VESSELS) == drinkable:
            return sname, grams
    return CATEGORY_DEFAULT_SERVING.get(category, (None, None))

def row_to_food(row):
    food = {
        "id": str(row["id"]).strip(),
        "name": str(row["name"]).strip(),
        "kcal": num(row["kcal"]),
        "baseUnit": str(row.get("baseUnit") or "g").strip(),
        "category": (str(row.get("category")).strip() if row.get("category") else None) or None,
    }
    for k in ("protein", "carbs", "fat", "sugar", "fiber", "salt"):
        food[k] = num(row.get(k))
    dn = row.get("defaultServingName")
    dg = row.get("defaultServingGrams")
    food["defaultServingName"] = (str(dn).strip() or None) if dn else None
    food["defaultServingGrams"] = num(dg)
    for field in ("kcal", "protein", "carbs", "fat", "sugar", "fiber", "salt", "defaultServingGrams"):
        raw = row.get(field)
        if raw is not None and str(raw).strip() not in ("", "-") and food[field] is None:
            raise ValueError(f"invalid numeric {field}={raw!r} for {food['id'] or food['name']}")
    return food

def load_core():
    with open(CORE, newline="", encoding="utf-8") as f:
        return [row_to_food(r) for r in csv.DictReader(f)]

def load_curated(path, label):
    if not os.path.exists(path):
        sys.exit(f"required curated source missing: {path}")
    with open(path, newline="", encoding="utf-8") as f:
        rows = [row_to_food(r) for r in csv.DictReader(f)]
    print(f"{label}: {len(rows)} rows")
    return rows

def load_dishes():
    return load_curated(DISHES, "dishes")

def load_fastfood():
    return load_curated(FASTFOOD, "fastfood")

def load_brands():
    return load_curated(BRANDS, "brands")

def load_bls(path):
    try:
        from openpyxl import load_workbook
    except ImportError:
        sys.exit("openpyxl required: pip3 install --user openpyxl")
    wb = load_workbook(path, read_only=True, data_only=True)
    ws = wb[wb.sheetnames[0]]
    it = ws.iter_rows(values_only=True)
    header = [str(c).strip() if c is not None else "" for c in next(it)]
    try:
        idx = {k: header.index(v) for k, v in COL.items()}
    except ValueError as e:
        sys.exit(f"BLS column not found: {e}\nHeader sample: {header[:10]}")
    foods, skipped = [], {"group": 0, "kcal": 0}
    for r in it:
        code = r[idx["id"]]
        if not code: continue
        group = str(code)[0]
        if group in EXCLUDE_GROUPS:
            skipped["group"] += 1
            continue
        kcal = num(r[idx["kcal"]])
        if kcal is None or kcal <= 0:
            skipped["kcal"] += 1
            continue
        food = {
            "id": str(code).strip(),
            "name": str(r[idx["name"]]).strip(),
            "kcal": kcal,
            "protein": num(r[idx["protein"]]),
            "carbs": num(r[idx["carbs"]]),
            "fat": num(r[idx["fat"]]),
            "sugar": num(r[idx["sugar"]]),
            "fiber": num(r[idx["fiber"]]),
            "salt": num(r[idx["salt"]]),
            "baseUnit": "g",
            "category": GROUP_CATEGORY.get(group),
        }
        sname, sgrams = assign_serving(food["name"], food["category"], food["kcal"])
        food["defaultServingName"] = sname
        food["defaultServingGrams"] = sgrams
        foods.append(food)
    print(f"BLS: kept {len(foods)}, skipped {skipped['group']} (noise groups U/X/Y), "
          f"{skipped['kcal']} (no kcal)")
    return foods

def dedup_by_matchkey(foods):
    """Keep first occurrence per match-key so the in-app catalog has unique keys
    (mirrors FoodTextNormalizer.matchKey). Core rows are added first → they win."""
    seen, out, dropped = set(), [], 0
    for f in foods:
        k = match_key(f["name"])
        if not f["name"] or k in seen:
            dropped += 1
            continue
        seen.add(k); out.append(f)
    if dropped:
        print(f"dedup: dropped {dropped} rows colliding on match-key (kept earliest)")
    return out

def validate(foods):
    seen, errors = set(), []
    for f in foods:
        if not f["id"] or f["id"] in seen: errors.append(f"dup/empty id: {f['id']}")
        seen.add(f["id"])
        if not f["name"]: errors.append(f"empty name: {f['id']}")
        if not (f["kcal"] and f["kcal"] > 0): errors.append(f"bad kcal: {f['id']} ({f['name']})")
        if f["baseUnit"] not in ("g", "ml"): errors.append(f"bad baseUnit: {f['id']}")
    return errors

def load_committed_rows():
    """Load every committed CSV-backed row in build-priority order."""
    return load_core() + load_dishes() + load_fastfood() + load_brands()

def include_in_bundle(food, manifest):
    """Retain CSV history, but do not ship products without an exact source."""
    food_id = food["id"]
    if not food_id.startswith(("br-", "ff-")):
        return True
    default_key = "brands_dach.csv" if food_id.startswith("br-") else "fastfood_brands.csv"
    record = manifest.get("products", {}).get(food_id, {})
    status = record.get("status", manifest.get("defaults", {}).get(default_key, {}).get("status"))
    return status != "unverified"

def attach_verified_barcodes(foods, manifest):
    """Bundle provenance and only GTINs backed by an exact product source."""
    products = manifest.get("products", {})
    defaults = manifest.get("defaults", {})
    alcohol = {
        "dish-aperolspritz": ("Aperol-Rezept: 90 ml Prosecco, 60 ml Aperol, 30 ml Soda. Nährwerte sind ein Schätzwert; Eis und Garnitur nicht eingerechnet.", "Aperol", "https://www.aperol.com/en-us/aperol-spritz-cocktail/"),
        "dish-hugo": ("St-Germain-Variante: 40 ml Holunderblütenlikör, 60 ml Prosecco, 60 ml Soda. Nährwerte sind ein Schätzwert; Eis und Garnitur nicht eingerechnet.", "St-Germain", "https://www.shopuk.stgermainliqueur.com/pages/st-germain-hugo-spritz-cocktail"),
        "dish-gintonic": ("Tanqueray-Variante: 50 ml Gin, 150 ml Tonic. Nährwerte sind ein Schätzwert; Eis und Garnitur nicht eingerechnet.", "Tanqueray", "https://www.tanqueray.com/en-gb/cocktails/gin-and-tonic-tanqueray-london-dry"),
    }
    for food in foods:
        food_id = food["id"]
        record = products.get(food_id, {})
        food.pop("barcode", None)
        for field in ("dataStatus", "sourceName", "sourceURL", "dataNote"):
            food.pop(field, None)
        if food_id.startswith("br-") or food_id.startswith("ff-"):
            default_key = "brands_dach.csv" if food_id.startswith("br-") else "fastfood_brands.csv"
            status = record.get("status", defaults.get(default_key, {}).get("status", "unverified"))
            source = record.get("source") or {}
            if status != "unverified":
                food["dataStatus"] = status
                if source.get("publisher"):
                    food["sourceName"] = source["publisher"]
                if source.get("url"):
                    food["sourceURL"] = source["url"]
                if status == "needs_recheck" and record.get("displayNote"):
                    food["dataNote"] = record["displayNote"]
        elif food_id in alcohol:
            food["dataStatus"] = "estimate"
            note, publisher, url = alcohol[food_id]
            food["sourceName"] = publisher
            food["sourceURL"] = url
            food["dataNote"] = note
        if record.get("status") == "verified" and record.get("barcode"):
            food["barcode"] = str(record["barcode"])
    return foods

def refresh_curated():
    """Overlay CSV-backed rows onto the committed full catalog.

    This keeps the BLS rows intact when the uncommitted BLS workbook is
    unavailable. New committed products are appended after collision checks.
    Two dish rows remain absent because BLS wins their normalized-name collision;
    the source manifest records those exclusions.
    """
    try:
        with open(OUT, encoding="utf-8") as f:
            existing = json.load(f)
    except (OSError, json.JSONDecodeError) as e:
        sys.exit(f"cannot refresh curated rows: invalid bundled catalog: {e}")

    manifest_path = os.path.join(REPO, "scripts/food_catalog_sources.json")
    try:
        with open(manifest_path, encoding="utf-8") as f:
            manifest = json.load(f)
    except (OSError, json.JSONDecodeError) as e:
        sys.exit(f"cannot refresh curated rows: invalid source manifest: {e}")
    excluded = set(manifest.get("dedupExclusions", {}))

    curated = [food for food in load_committed_rows() if include_in_bundle(food, manifest)]
    errors = validate(curated)
    if errors:
        sys.exit("VALIDATION FAILED:\n" + "\n".join(errors[:25]))
    overlay = {food["id"]: food for food in curated}
    existing_ids = {food.get("id") for food in existing}
    missing = set(overlay) - existing_ids - excluded
    stale_exclusions = sorted(excluded - (set(overlay) - existing_ids))
    if stale_exclusions:
        sys.exit("stale dedup exclusions: " + ", ".join(stale_exclusions))

    refreshed = [overlay.get(food.get("id"), food) for food in existing if include_in_bundle(food, manifest)]
    seen_keys = {match_key(food["name"]): food["id"] for food in refreshed}
    added = 0
    for food in curated:
        if food["id"] not in missing:
            continue
        key = match_key(food["name"])
        if key in seen_keys:
            sys.exit(f"new curated row {food['id']} collides with {seen_keys[key]}: {food['name']}")
        seen_keys[key] = food["id"]
        refreshed.append(food)
        added += 1
    refreshed = attach_verified_barcodes(refreshed, manifest)
    refreshed = polish(refreshed, match_key)
    errors = validate(refreshed)
    if errors:
        sys.exit("VALIDATION FAILED:\n" + "\n".join(errors[:25]))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(refreshed, f, ensure_ascii=False, indent=0)
    print(f"Refreshed {len(existing_ids & set(overlay))} curated rows; added {added}; preserved {len(refreshed)} total foods -> {OUT}")

def main():
    ap = argparse.ArgumentParser()
    modes = ap.add_mutually_exclusive_group(required=True)
    modes.add_argument("--bls")
    modes.add_argument("--self-test", action="store_true")
    modes.add_argument("--refresh-curated", action="store_true")
    a = ap.parse_args()
    if a.refresh_curated:
        refresh_curated()
        return
    if a.self_test:
        foods = load_committed_rows()
        errors = validate(foods)
        if errors:
            sys.exit("VALIDATION FAILED:\n" + "\n".join(errors[:25]))
        print(f"Self-test passed for {len(foods)} committed CSV rows; bundled JSON was not changed")
        return
    foods = load_core()                      # core first → wins match-key ties
    if a.bls:
        foods += load_bls(a.bls)             # real BLS data wins over dish estimates
    foods += load_dishes()                   # curated dishes fill the composite-meal gap
    foods += load_fastfood()                 # official fast-food chain items
    foods += load_brands()                   # packaged DACH brand products
    foods = dedup_by_matchkey(foods)
    manifest_path = os.path.join(REPO, "scripts/food_catalog_sources.json")
    with open(manifest_path, encoding="utf-8") as f:
        manifest = json.load(f)
        foods = attach_verified_barcodes([food for food in foods if include_in_bundle(food, manifest)], manifest)
    foods = polish(foods, match_key)
    errors = validate(foods)
    if errors:
        sys.exit("VALIDATION FAILED:\n" + "\n".join(errors[:25]))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(foods, f, ensure_ascii=False, indent=0)
    print(f"Wrote {len(foods)} foods -> {OUT}")

if __name__ == "__main__":
    main()
