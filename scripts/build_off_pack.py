#!/usr/bin/env python3
"""Build OFFProductsDACH.json, the bundled offline product pack.

Input: a parquet extract of DACH products from the Open Food Facts dump
(https://huggingface.co/datasets/openfoodfacts/product-database, ODbL 1.0),
produced by scripts/extract_off_dach.py. Requires duckdb.

    python3 scripts/build_off_pack.py /path/to/dach.parquet [--max 60000]

Keeps products with plausible, complete per-100 g nutrition, dedups by
barcode and by brand+name, prefers Austrian products and popular scans, and
writes compact rows: [code, name, brand, kcal, protein, carbs, fat, sugar,
fiber, salt, servingAmount, uniqueScans(, "ml" for drinks)].

Licence: the data file is ODbL (share-alike applies to the data, not the app).
Attribution "Daten: Open Food Facts (ODbL)" is shown in Settings.
"""
import argparse, datetime, json, os, re, sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(REPO, "GabrielFuel/GabrielFuel/Resources/OFFProductsDACH.json")
CATALOG = os.path.join(REPO, "GabrielFuel/GabrielFuel/Resources/GenericFoods.json")
# GS1 company prefixes: Germany 400-440, Austria 900-919, Switzerland 760-769.
DACH_PREFIXES = tuple(str(p) for p in list(range(400, 441)) + list(range(900, 920)) + list(range(760, 770)))


def norm(s):
    s = (s or "").lower().replace("ä", "ae").replace("ö", "oe").replace("ü", "ue").replace("ß", "ss")
    return " ".join("".join(c if c.isalnum() else " " for c in s).split())


JUNK_NAME = re.compile(r"[€$\\|]|[\U0001F000-\U0001FFFF\u2600-\u27BF]|\d+\s*x\s+\w+.*\d+\s*x\s")
PACK_SIZE = re.compile(r"[,\s]+(?:\d+\s*x\s*)?\d+(?:[.,]\d+)?\s*(?:g|kg|ml|l|cl)\b\.?$", re.I)


def tidy_case(name):
    """'PROTEIN BAR' -> 'Protein Bar'; leaves mixed-case names alone."""
    letters = [c for c in name if c.isalpha()]
    if len(letters) < 6 or not all(c.isupper() for c in letters):
        return name
    return " ".join(w if len(w) <= 3 else w[:1] + w[1:].lower() for w in name.split(" "))


def clean_name(name, brand):
    """Returns (name, brand), or (None, brand) for shelf-label junk
    ("1.29€ 500-g-Netz 1kg = 2.58€", "Lätta \\\\ 🔺 3x Rama")."""
    name = re.sub(r"\s+", " ", name or "").strip(" -,")
    brand = (brand or "").split(",")[0].strip()
    if JUNK_NAME.search(name):
        return None, (brand or None)
    name = re.sub(r"[®™©]", "", name).replace(" · ", " ").replace("·", " ")
    for _ in range(2):  # "Mandeldrink, 1 L" / "Joghurt 400g"
        shorter = PACK_SIZE.sub("", name).strip(" -,")
        if len(shorter) >= 3:
            name = shorter
    name = tidy_case(re.sub(r"\s+", " ", name).strip())
    return name, (brand or None)


def plausible(r):
    kcal, p, c, f = r["kcal"], r["protein"], r["carbs"], r["fat"]
    if None in (kcal, p, c, f):
        return False
    if not (0 < kcal <= 900):
        return False
    vals = [p, c, f] + [r[k] for k in ("sugar", "fiber", "salt") if r[k] is not None]
    if any(v < 0 or v > 100 for v in vals):
        return False
    if p + c + f > 101:
        return False
    if r["sugar"] is not None and r["sugar"] > c + 0.5:
        return False
    atwater = 4 * p + 4 * c + 9 * f
    # Alcohol and fibre/polyols explain gaps; only reject clear data-entry errors.
    if kcal >= 40 and not (0.6 * kcal <= atwater <= 1.35 * kcal):
        return False
    return True


LIQUID = re.compile(r"\d\s*(?:ml|cl|l)\b|liter|litre", re.I)


def serving(r):
    """(amount, unit) of one realistic portion, or (None, None).

    OFF often records the whole package as the serving (milk 1000 g, a 375 g
    praline box). The app pre-selects that serving, so a single tap would log
    the entire pack: keep drinks up to a 0.5 l bottle, solids up to 350 g.
    """
    try:
        amount = float(str(r["serving_quantity"]).replace(",", "."))
    except (TypeError, ValueError):
        return None, None
    liquid = bool(LIQUID.search(f"{r['serving_size'] or ''} {r['quantity'] or ''}"))
    if not (1 <= amount <= (500 if liquid else 350)):
        return None, None
    return round(amount, 1), ("ml" if liquid else "g")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("parquet")
    ap.add_argument("--max", type=int, default=60000)
    a = ap.parse_args()
    try:
        import duckdb
    except ImportError:
        sys.exit("duckdb required: pip install duckdb")

    con = duckdb.connect()
    rows = con.sql(f"""
        SELECT code, name, brands, kcal, protein, carbs, fat, sugar, fiber, salt,
               serving_quantity, serving_size, quantity, coalesce(unique_scans_n, 0) AS scans,
               coalesce(completeness, 0) AS completeness,
               list_contains(countries_tags, 'en:austria') AS at, lang
        FROM read_parquet('{a.parquet}')
        WHERE name IS NOT NULL AND code IS NOT NULL
    """).fetchall()
    cols = ["code", "name", "brands", "kcal", "protein", "carbs", "fat", "sugar", "fiber", "salt",
            "serving_quantity", "serving_size", "quantity", "scans", "completeness", "at", "lang"]
    with open(CATALOG, encoding="utf-8") as f:
        catalog_codes = {food["barcode"] for food in json.load(f) if food.get("barcode")}

    kept, seen_codes, seen_names = [], set(), {}
    stats = {"total": len(rows), "implausible": 0, "badcode": 0, "dup": 0}
    for raw in rows:
        r = dict(zip(cols, raw))
        code = str(r["code"]).strip()
        if not re.fullmatch(r"\d{8,14}", code) or code in catalog_codes:
            stats["badcode"] += 1
            continue
        # Products merely also-sold in DACH (French/Italian labels) clutter a
        # German search: keep German-language products or DACH GS1 prefixes.
        if not (r["lang"] == "de" or r["at"] or code.startswith(DACH_PREFIXES)):
            stats["foreign"] = stats.get("foreign", 0) + 1
            continue
        if not plausible(r):
            stats["implausible"] += 1
            continue
        name, brand = clean_name(r["name"], r["brands"])
        if not name or not (2 <= len(name) <= 90):
            stats["implausible"] += 1
            continue
        if code in seen_codes:
            stats["dup"] += 1
            continue
        seen_codes.add(code)
        # Popularity: scans dominate, completeness and Austria break ties.
        score = r["scans"] * 10 + r["completeness"] * 5 + (8 if r["at"] else 0)
        key = norm(f"{brand or ''} {name}")
        amount, unit = serving(r)
        row = [code, name, brand, round(r["kcal"], 1), round(r["protein"], 1), round(r["carbs"], 1),
               round(r["fat"], 1),
               None if r["sugar"] is None else round(r["sugar"], 1),
               None if r["fiber"] is None else round(r["fiber"], 1),
               None if r["salt"] is None else round(r["salt"], 2),
               amount, int(r["scans"])]
        if unit == "ml":
            row.append("ml")
        prev = seen_names.get(key)
        if prev is not None:
            stats["dup"] += 1
            if score > kept[prev][0]:
                kept[prev] = (score, row)
            continue
        seen_names[key] = len(kept)
        kept.append((score, row))

    kept.sort(key=lambda t: -t[0])
    out_rows = [row for _, row in kept[: a.max]]
    doc = {
        "version": 1,
        "source": "Open Food Facts (ODbL 1.0), openfoodfacts.org",
        "built": datetime.date.today().isoformat(),
        "rows": out_rows,
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
    print(f"stats: {stats}; kept {len(kept)} plausible unique, wrote {len(out_rows)} "
          f"({os.path.getsize(OUT) / 1e6:.1f} MB) -> {OUT}")
    from build_off_sqlite import build_sqlite
    sqlite_count = build_sqlite()
    print(f"built SQLite FTS5 pack with {sqlite_count} products")


if __name__ == "__main__":
    main()
