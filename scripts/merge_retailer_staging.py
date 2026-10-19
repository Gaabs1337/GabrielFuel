#!/usr/bin/env python3
"""Merge reviewed retailer staging files into the CSV and source manifest.

Usage: python3 scripts/merge_retailer_staging.py --apply scripts/import_staging_hofer.json scripts/import_staging_lidl.json
"""

from __future__ import annotations

import argparse
import csv
import io
import json
import os
import tempfile
from pathlib import Path

from audit_food_catalog import match_key as audit_match_key
from build_generic_foods import match_key as bundle_match_key

ROOT = Path(__file__).resolve().parents[1]
CSV = ROOT / "scripts/brands_dach.csv"
MANIFEST = ROOT / "scripts/food_catalog_sources.json"
CATALOG = ROOT / "GabrielFuel/GabrielFuel/Resources/GenericFoods.json"
NUTRIENTS = ("kcal", "protein", "carbs", "fat", "sugar", "fiber", "salt")


def read_staging(path: Path) -> tuple[list[dict], dict[str, dict]]:
    data = json.loads(path.read_text())
    if isinstance(data, list):
        rows = [item["row"] for item in data]
        records = {item["row"]["id"]: item["record"] for item in data}
    else:
        rows = data["rows"]
        records = data.get("records", data.get("products"))
    if not isinstance(rows, list) or not isinstance(records, dict) or len(rows) != len(records):
        raise ValueError(f"Invalid staging shape: {path}")
    return rows, records


def validate(rows: list[dict], records: dict[str, dict], existing: list[dict], catalog: list[dict]) -> None:
    ids = {row["id"] for row in existing}
    bundle_keys = {bundle_match_key(row["name"]) for row in catalog}
    audit_keys = {audit_match_key(row["name"]) for row in existing}
    for row in rows:
        food_id, name = row["id"], row["name"]
        if food_id in ids or bundle_match_key(name) in bundle_keys or audit_match_key(name) in audit_keys:
            raise ValueError(f"Duplicate food ID or name: {food_id} {name}")
        if row["baseUnit"] not in ("g", "ml"):
            raise ValueError(f"Invalid base unit: {food_id}")
        record = records.get(food_id)
        if not record or record.get("status") != "verified" or not record.get("source", {}).get("url", "").startswith("https://"):
            raise ValueError(f"Missing verified primary source: {food_id}")
        snapshot = record.get("nutritionPer100") or {}
        for key in NUTRIENTS:
            raw = row.get(key)
            current = None if raw in (None, "") else float(raw)
            expected = snapshot.get(key)
            if current != expected:
                raise ValueError(f"Nutrition snapshot mismatch: {food_id} {key}: {current} != {expected}")
        if row["kcal"] in (None, ""):
            raise ValueError(f"Missing kcal: {food_id}")
        ids.add(food_id)
        bundle_keys.add(bundle_match_key(name))
        audit_keys.add(audit_match_key(name))


def atomic_write(path: Path, data: str) -> None:
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                     prefix=f".{path.name}.", delete=False) as stream:
        stream.write(data)
        temp = Path(stream.name)
    os.replace(temp, path)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("staging", type=Path, nargs="+")
    args = parser.parse_args()
    with CSV.open(newline="", encoding="utf-8") as stream:
        reader = csv.DictReader(stream)
        fields = reader.fieldnames
        existing = list(reader)
    if not fields:
        raise ValueError("CSV has no header")
    manifest = json.loads(MANIFEST.read_text())
    catalog = json.loads(CATALOG.read_text())
    all_rows: list[dict] = []
    all_records: dict[str, dict] = {}
    for path in args.staging:
        rows, records = read_staging(path)
        all_rows.extend(rows)
        for food_id, record in records.items():
            if food_id in all_records:
                raise ValueError(f"Duplicate staged ID: {food_id}")
            all_records[food_id] = record
    validate(all_rows, all_records, existing, catalog)
    if any(set(row) != set(fields) for row in all_rows):
        raise ValueError("Staged CSV fields do not match committed header")
    if any(food_id in manifest["products"] for food_id in all_records):
        raise ValueError("Staged source record already exists")
    print(f"Validated {len(all_rows)} new, unique, sourced products")
    if not args.apply:
        return 0
    output = io.StringIO()
    writer = csv.DictWriter(output, fieldnames=fields, lineterminator="\n")
    writer.writeheader()
    writer.writerows(existing + all_rows)
    manifest["products"].update(all_records)
    atomic_write(CSV, output.getvalue())
    atomic_write(MANIFEST, json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    print(f"Appended {len(all_rows)} products to catalog sources")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
