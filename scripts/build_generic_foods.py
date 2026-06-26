#!/usr/bin/env python3
"""Build GenericFoods.json for GabrielFuel.

Merges the hand-curated core (generic_foods_core.csv) with a curated subset of
the Bundeslebensmittelschlüssel (BLS) 4.0 spreadsheet.

Usage:
    # Core only (no BLS file needed) — rewrites the JSON from the curated core:
    python3 scripts/build_generic_foods.py --self-test

    # Full build from the BLS 4.0 "Daten" xlsx (CC BY 4.0, Max-Rubner-Institut;
    # NOT committed — see README). Curation is rule-based by BLS food group:
    python3 scripts/build_generic_foods.py --bls /path/to/BLS_4_0_Daten_2025_DE.xlsx

Output: GabrielFuel/GabrielFuel/Resources/GenericFoods.json

Attribution required by CC BY 4.0:
    Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0
    – Deutsche Nährstoffdatenbank. Karlsruhe.
"""
import argparse, csv, json, os, sys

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

def assign_serving(name, category):
    """Pick a natural default serving: first matching keyword rule, else the
    category fallback, else None (→ plain 100 g/ml base)."""
    n = normalize(name)
    for needs, sname, grams in SERVING_RULES:
        if all(k in n for k in needs):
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
    return food

def load_core():
    with open(CORE, newline="", encoding="utf-8") as f:
        return [row_to_food(r) for r in csv.DictReader(f)]

def load_curated(path, label):
    if not os.path.exists(path): return []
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
        sname, sgrams = assign_serving(food["name"], food["category"])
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

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bls")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    foods = load_core()                      # core first → wins match-key ties
    if a.bls:
        foods += load_bls(a.bls)             # real BLS data wins over dish estimates
    foods += load_dishes()                   # curated dishes fill the composite-meal gap
    foods += load_fastfood()                 # official fast-food chain items
    foods += load_brands()                   # packaged DACH brand products
    foods = dedup_by_matchkey(foods)
    errors = validate(foods)
    if errors:
        sys.exit("VALIDATION FAILED:\n" + "\n".join(errors[:25]))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(foods, f, ensure_ascii=False, indent=0)
    print(f"Wrote {len(foods)} foods -> {OUT}")

if __name__ == "__main__":
    main()
