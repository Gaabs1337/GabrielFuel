#!/usr/bin/env python3
"""Build GenericFoods.json for GabrielFuel.

Merges the hand-curated core (generic_foods_core.csv) with a curated subset of
the Bundeslebensmittelschlüssel (BLS) 4.0 spreadsheet, if provided.

Usage:
    # Validate schema on the core only (no BLS needed) and rewrite JSON from core:
    python3 scripts/build_generic_foods.py --self-test

    # Full build (requires the downloaded BLS 4.0 xlsx; not committed — see README):
    python3 scripts/build_generic_foods.py --bls /path/to/BLS_4_0_Daten_2025_DE.xlsx \
        --allowlist scripts/bls_allowlist.csv

Output: GabrielFuel/GabrielFuel/Resources/GenericFoods.json
"""
import argparse, csv, json, os, sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(REPO, "GabrielFuel/GabrielFuel/Resources/GenericFoods.json")
CORE = os.path.join(REPO, "scripts/generic_foods_core.csv")
FIELDS = ["id","name","kcal","protein","carbs","fat","sugar","fiber","salt",
          "baseUnit","category","defaultServingName","defaultServingGrams"]
OPTIONAL_NUM = ["protein","carbs","fat","sugar","fiber","salt","defaultServingGrams"]

def num(v):
    if v is None or str(v).strip() == "": return None
    return float(str(v).replace(",", "."))

def row_to_food(row):
    food = {
        "id": row["id"].strip(),
        "name": row["name"].strip(),
        "kcal": float(str(row["kcal"]).replace(",", ".")),
        "baseUnit": row["baseUnit"].strip(),
        "category": (row.get("category") or "").strip() or None,
        "defaultServingName": (row.get("defaultServingName") or "").strip() or None,
    }
    for k in ["protein","carbs","fat","sugar","fiber","salt"]:
        food[k] = num(row.get(k))
    food["defaultServingGrams"] = num(row.get("defaultServingGrams"))
    return food

def load_core():
    with open(CORE, newline="", encoding="utf-8") as f:
        return [row_to_food(r) for r in csv.DictReader(f)]

def load_bls(path, allowlist_path):
    try:
        from openpyxl import load_workbook
    except ImportError:
        sys.exit("openpyxl required: pip install openpyxl")
    allow = set()
    with open(allowlist_path, newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            allow.add(r["sbls"].strip())
    wb = load_workbook(path, read_only=True, data_only=True)
    ws = wb.active
    header = [str(c.value).strip() if c.value else "" for c in next(ws.iter_rows(max_row=1))]
    def col(name): return header.index(name)
    foods = []
    for r in ws.iter_rows(min_row=2, values_only=True):
        sbls = str(r[col("SBLS")]).strip() if r[col("SBLS")] else ""
        if sbls not in allow:
            continue
        kcal = r[col("GCAL")]
        if kcal in (None, ""):
            continue
        foods.append({
            "id": sbls, "name": str(r[col("ST")]).strip(),
            "kcal": float(kcal),
            "protein": num(r[col("ZE")]), "carbs": num(r[col("ZK")]), "fat": num(r[col("ZF")]),
            "sugar": num(r[col("ZZ")]), "fiber": num(r[col("ZB")]), "salt": None,
            "baseUnit": "g", "category": None,
            "defaultServingName": None, "defaultServingGrams": None,
        })
    return foods

def validate(foods):
    seen, errors = set(), []
    for f in foods:
        if not f["id"] or f["id"] in seen: errors.append(f"dup/empty id: {f['id']}")
        seen.add(f["id"])
        if not f["name"]: errors.append(f"empty name: {f['id']}")
        if not (f["kcal"] and f["kcal"] > 0): errors.append(f"bad kcal: {f['id']}")
        if f["baseUnit"] not in ("g","ml"): errors.append(f"bad baseUnit: {f['id']}")
    return errors

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bls"); ap.add_argument("--allowlist")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    foods = load_core()
    if a.bls:
        if not a.allowlist: sys.exit("--allowlist required with --bls")
        core_ids = {f["id"] for f in foods}
        for f in load_bls(a.bls, a.allowlist):
            if f["id"] not in core_ids:
                foods.append(f)
    errors = validate(foods)
    if errors:
        sys.exit("VALIDATION FAILED:\n" + "\n".join(errors[:20]))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(foods, f, ensure_ascii=False, indent=0)
    print(f"Wrote {len(foods)} foods -> {OUT}")

if __name__ == "__main__":
    main()
