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
        foods.append({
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
            "defaultServingName": None,
            "defaultServingGrams": None,
        })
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
        foods += load_bls(a.bls)
    foods = dedup_by_matchkey(foods)
    errors = validate(foods)
    if errors:
        sys.exit("VALIDATION FAILED:\n" + "\n".join(errors[:25]))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(foods, f, ensure_ascii=False, indent=0)
    print(f"Wrote {len(foods)} foods -> {OUT}")

if __name__ == "__main__":
    main()
