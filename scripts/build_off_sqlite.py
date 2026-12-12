#!/usr/bin/env python3
"""Build OFFProductsDACH.sqlite (SQLite FTS5) from OFFProductsDACH.json.

Replaces in-memory 50k-row JSON decoding on app launch with a read-only,
indexed SQLite database:
- Near-zero startup time and RAM footprint
- O(log N) barcode lookup via `idx_products_code`
- Sub-millisecond prefix & multi-token search via FTS5 (`products_fts`)
  using the exact German/Austrian normalization rules from FoodTextNormalizer.swift.

Usage:
    python3 scripts/build_off_sqlite.py
"""

from __future__ import annotations

import json
import os
import sqlite3
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
JSON_PATH = REPO / "GabrielFuel/GabrielFuel/Resources/OFFProductsDACH.json"
SQLITE_PATH = REPO / "GabrielFuel/GabrielFuel/Resources/OFFProductsDACH.sqlite"

# Keep in sync with `FoodTextNormalizer.austrianAliases` in Swift.
AUSTRIAN_ALIASES = {
    "topfen": "quark",
    "erdaepfel": "kartoffel",
    "erdaepfeln": "kartoffel",
    "paradeiser": "tomate",
    "faschiertes": "hackfleisch",
    "melanzani": "aubergine",
    "karfiol": "blumenkohl",
    "kohlsprossen": "rosenkohl",
    "kukuruz": "mais",
    "marille": "aprikose",
    "marillen": "aprikose",
    "ribisel": "johannisbeere",
    "obers": "sahne",
    "schlagobers": "schlagsahne",
    "semmel": "broetchen",
    "semmeln": "broetchen",
    "staubzucker": "puderzucker",
    "germ": "hefe",
    "fisolen": "bohne",
    "fisole": "bohne",
    "schwammerl": "champignon",
    "schwammerln": "champignon",
    "eierschwammerl": "pfifferling",
    "eierschwammerln": "pfifferling",
    "vogerlsalat": "feldsalat",
    "kren": "meerrettich",
    "zwetschke": "zwetschge",
    "zwetschken": "zwetschge",
    "ribisl": "johannisbeere",
    "powidl": "pflaumenmus",
    "eierspeis": "ruehrei",
    "eierspeise": "ruehrei",
    "topfenstrudel": "quarkstrudel",
    "topfenknoedel": "quarkknoedel",
    "hendl": "haehnchen",
    "hendln": "haehnchen",
}


def normalize_text(text: str) -> str:
    folded = (
        (text or "")
        .lower()
        .replace("ä", "ae")
        .replace("ö", "oe")
        .replace("ü", "ue")
        .replace("ß", "ss")
    )
    cleaned = "".join(ch if ch.isalnum() else " " for ch in folded)
    tokens = [AUSTRIAN_ALIASES.get(tok, tok) for tok in cleaned.split()]
    return " ".join(tokens)


def build_sqlite(json_path: Path = JSON_PATH, sqlite_path: Path = SQLITE_PATH) -> int:
    with json_path.open("r", encoding="utf-8") as handle:
        doc = json.load(handle)
    rows = doc.get("rows", [])

    tmp_path = sqlite_path.with_suffix(".sqlite.tmp")
    if tmp_path.exists():
        tmp_path.unlink()

    con = sqlite3.connect(str(tmp_path))
    try:
        con.execute("PRAGMA page_size = 4096;")
        con.execute("PRAGMA journal_mode = OFF;")
        con.execute("PRAGMA synchronous = OFF;")
        con.execute(
            """
            CREATE TABLE products (
                id INTEGER PRIMARY KEY,
                code TEXT NOT NULL,
                name TEXT NOT NULL,
                brand TEXT,
                kcal REAL NOT NULL,
                protein REAL,
                carbs REAL,
                fat REAL,
                sugar REAL,
                fiber REAL,
                salt REAL,
                serving_amount REAL,
                serving_unit TEXT NOT NULL,
                scans INTEGER NOT NULL,
                normalized TEXT NOT NULL
            )
            """
        )

        batch = []
        seen_codes: set[str] = set()
        inserted = 0
        for row in rows:
            if len(row) < 12:
                continue
            code = row[0]
            name = row[1]
            kcal = row[3]
            if not isinstance(code, str) or not isinstance(name, str) or kcal is None:
                continue
            if code in seen_codes:
                continue
            seen_codes.add(code)
            brand = row[2] if isinstance(row[2], str) and row[2] else None
            serving_unit = row[12] if len(row) > 12 and isinstance(row[12], str) else "g"
            text = f"{brand} {name}" if brand else name
            normalized = normalize_text(text)
            batch.append(
                (
                    inserted,
                    code,
                    name,
                    brand,
                    float(kcal),
                    None if row[4] is None else float(row[4]),
                    None if row[5] is None else float(row[5]),
                    None if row[6] is None else float(row[6]),
                    None if row[7] is None else float(row[7]),
                    None if row[8] is None else float(row[8]),
                    None if row[9] is None else float(row[9]),
                    None if row[10] is None else float(row[10]),
                    serving_unit,
                    int(row[11] or 0),
                    normalized,
                )
            )
            inserted += 1

        con.executemany(
            """
            INSERT INTO products (
                id, code, name, brand, kcal, protein, carbs, fat,
                sugar, fiber, salt, serving_amount, serving_unit, scans, normalized
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            batch,
        )

        # Barcode index for instant offline scans.
        con.execute("CREATE UNIQUE INDEX idx_products_code ON products(code);")

        # External-content FTS5 index: avoids duplicating product strings while
        # giving ~1 ms prefix & multi-token search with compact bundle size.
        con.execute(
            """
            CREATE VIRTUAL TABLE products_fts USING fts5(
                normalized,
                content='products',
                content_rowid='id',
                tokenize='ascii'
            );
            """
        )
        con.execute("INSERT INTO products_fts(products_fts) VALUES('rebuild');")
        con.execute("INSERT INTO products_fts(products_fts) VALUES('optimize');")
        con.commit()
        con.execute("VACUUM;")
        con.execute("PRAGMA query_only = ON;")
    finally:
        con.close()

    os.replace(tmp_path, sqlite_path)
    return inserted


def main() -> None:
    count = build_sqlite()
    size_mb = SQLITE_PATH.stat().st_size / 1_000_000
    print(f"Built {SQLITE_PATH} with {count} products ({size_mb:.2f} MB)")


if __name__ == "__main__":
    main()
