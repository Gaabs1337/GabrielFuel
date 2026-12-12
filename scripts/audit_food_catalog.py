#!/usr/bin/env python3
"""Deterministic, read-only audit for GabrielFuel's food catalog.

The audit intentionally does not fetch the network. Primary-source research is
recorded in ``food_catalog_sources.json`` and can therefore be reviewed, diffed,
and rechecked independently from a build.
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import re
import sys
from collections import Counter
from dataclasses import dataclass, asdict
from datetime import date
from pathlib import Path
from typing import Any, Iterable


_SCRIPTS_DIR = str(Path(__file__).resolve().parent)
if _SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, _SCRIPTS_DIR)

from catalog_polish import fill_trace_macros, infer_category, short_name

REPO = Path(__file__).resolve().parents[1]
CATALOG = REPO / "GabrielFuel/GabrielFuel/Resources/GenericFoods.json"
MANIFEST = REPO / "scripts/food_catalog_sources.json"
CSV_SOURCES = (
    REPO / "scripts/generic_foods_core.csv",
    REPO / "scripts/dishes_zeitgeist.csv",
    REPO / "scripts/fastfood_brands.csv",
    REPO / "scripts/brands_dach.csv",
)
CURATED_PRODUCT_FILES = {"fastfood_brands.csv", "brands_dach.csv"}

EXPECTED_COLUMNS = (
    "id", "name", "kcal", "protein", "carbs", "fat", "sugar", "fiber",
    "salt", "baseUnit", "category", "defaultServingName",
    "defaultServingGrams",
)
NUMERIC_COLUMNS = (
    "kcal", "protein", "carbs", "fat", "sugar", "fiber", "salt",
    "defaultServingGrams",
)
NUTRIENT_COLUMNS = ("protein", "carbs", "fat", "sugar", "fiber", "salt")
SOURCE_NUTRITION_COLUMNS = ("kcal",) + NUTRIENT_COLUMNS
VALID_SOURCE_STATUSES = {"verified", "needs_recheck", "unverified"}
GTIN_RE = re.compile(r"^(?:\d{8}|\d{12,14})$")
AUSTRIAN_ALIASES = {
    "topfen": "quark", "erdaepfel": "kartoffel", "erdaepfeln": "kartoffel",
    "paradeiser": "tomate", "faschiertes": "hackfleisch",
    "melanzani": "aubergine", "karfiol": "blumenkohl",
    "kohlsprossen": "rosenkohl", "kukuruz": "mais", "marille": "aprikose",
    "marillen": "aprikose", "ribisel": "johannisbeere", "obers": "sahne",
    "schlagobers": "schlagsahne", "semmel": "broetchen",
    "semmeln": "broetchen", "staubzucker": "puderzucker", "germ": "hefe",
}


@dataclass(frozen=True)
class Finding:
    severity: str
    code: str
    message: str
    food_id: str | None = None
    source_file: str | None = None
    line: int | None = None


def _finding(
    findings: list[Finding], severity: str, code: str, message: str,
    row: dict[str, Any] | None = None,
) -> None:
    findings.append(Finding(
        severity=severity,
        code=code,
        message=message,
        food_id=None if row is None else row.get("id"),
        source_file=None if row is None else row.get("_source_file"),
        line=None if row is None else row.get("_line"),
    ))


def parse_number(value: Any) -> float | None:
    if value is None or str(value).strip() == "":
        return None
    try:
        number = float(str(value).replace(",", "."))
    except ValueError:
        return None
    return number if math.isfinite(number) else None


def normalize_name(value: str) -> str:
    value = value.casefold().replace("ä", "ae").replace("ö", "oe")
    value = value.replace("ü", "ue").replace("ß", "ss")
    tokens = "".join(c if c.isalnum() else " " for c in value).split()
    return " ".join(AUSTRIAN_ALIASES.get(token, token) for token in tokens)


def match_key(value: str) -> str:
    normalized = normalize_name(value)
    if normalized == "aepfel":
        return "apfel"
    for suffix in ("en", "n", "e", "s"):
        if len(normalized) > len(suffix) + 2 and normalized.endswith(suffix):
            return normalized[:-len(suffix)]
    return normalized


def load_csv_rows(path: Path, findings: list[Finding]) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if tuple(reader.fieldnames or ()) != EXPECTED_COLUMNS:
            _finding(
                findings, "error", "csv_schema",
                f"{path.name}: expected columns {EXPECTED_COLUMNS}, got {reader.fieldnames}",
            )
        for line, raw in enumerate(reader, start=2):
            row = dict(raw)
            row["_source_file"] = path.name
            row["_line"] = line
            rows.append(row)
    return rows


def validate_rows(rows: list[dict[str, Any]], findings: list[Finding]) -> None:
    id_counts = Counter(row.get("id", "").strip() for row in rows)
    key_counts = Counter(match_key(row.get("name", "")) for row in rows)

    for row in rows:
        food_id = row.get("id", "").strip()
        name = row.get("name", "").strip()
        if not food_id:
            _finding(findings, "error", "empty_id", "Food ID is empty", row)
        elif id_counts[food_id] > 1:
            _finding(findings, "error", "duplicate_id", f"Duplicate ID: {food_id}", row)
        if not name:
            _finding(findings, "error", "empty_name", "Food name is empty", row)
        elif key_counts[match_key(name)] > 1:
            _finding(
                findings, "error", "duplicate_match_key",
                f"Name collides after app normalization: {name!r}", row,
            )
        if row.get("baseUnit") not in {"g", "ml"}:
            _finding(
                findings, "error", "invalid_base_unit",
                f"baseUnit must be g or ml, got {row.get('baseUnit')!r}", row,
            )

        numbers: dict[str, float | None] = {}
        for column in NUMERIC_COLUMNS:
            raw = row.get(column, "")
            value = parse_number(raw)
            numbers[column] = value
            if str(raw).strip() and value is None:
                _finding(
                    findings, "error", "invalid_number",
                    f"{column} is not a finite number: {raw!r}", row,
                )
            elif value is not None and value < 0:
                _finding(
                    findings, "error", "negative_number",
                    f"{column} must not be negative: {value}", row,
                )

        if numbers["kcal"] is None or numbers["kcal"] <= 0:
            _finding(findings, "error", "invalid_kcal", "kcal must be greater than zero", row)
        for column in NUTRIENT_COLUMNS:
            value = numbers[column]
            if value is not None and value > 100:
                _finding(
                    findings, "error", "nutrient_over_100",
                    f"{column} exceeds 100 per 100 g/ml: {value}", row,
                )
        if (
            numbers["sugar"] is not None and numbers["carbs"] is not None
            and numbers["sugar"] > numbers["carbs"] + 0.01
        ):
            _finding(findings, "error", "sugar_over_carbs", "sugar exceeds carbohydrates", row)

        serving_name = row.get("defaultServingName", "").strip()
        serving_grams = numbers["defaultServingGrams"]
        if bool(serving_name) != (serving_grams is not None):
            _finding(
                findings, "error", "incomplete_serving",
                "default serving name and grams must either both be present or both be empty", row,
            )
        elif serving_grams is not None and serving_grams <= 0:
            _finding(findings, "error", "invalid_serving", "default serving must be positive", row)

        # Atwater is a plausibility signal, not proof. Alcoholic drinks are an
        # expected exception because ethanol contributes 7 kcal/g but is not a
        # declared macro in this schema.
        macros = [numbers[name] for name in ("protein", "carbs", "fat")]
        if numbers["kcal"] and all(value is not None for value in macros):
            protein, carbs, fat = (float(value) for value in macros)
            # EU labels include about 2 kcal per gram of dietary fibre. Without
            # it, high-fibre foods appear to be false outliers.
            fibre = float(numbers["fiber"] or 0)
            atwater = 4 * protein + 4 * carbs + 9 * fat + 2 * fibre
            delta = abs(atwater - numbers["kcal"])
            threshold = max(35.0, numbers["kcal"] * 0.15)
            if delta > threshold:
                alcohol = any(token in normalize_name(name) for token in (
                    "aperol", "hugo", "gin tonic", "rotwein", "weisswein", "prosecco",
                ))
                _finding(
                    findings, "warning", "atwater_alcohol" if alcohol else "atwater_outlier",
                    f"label kcal differs from 4P+4C+9F+2Fi by {delta:.1f} kcal",
                    row,
                )


def _comparable_csv_row(row: dict[str, Any]) -> dict[str, Any]:
    result: dict[str, Any] = {
        "id": row["id"].strip(),
        "name": row["name"].strip(),
        "kcal": parse_number(row["kcal"]),
        "baseUnit": row["baseUnit"].strip(),
        "category": row["category"].strip() or None,
    }
    for field in NUTRIENT_COLUMNS:
        result[field] = parse_number(row[field])
    result["defaultServingName"] = row["defaultServingName"].strip() or None
    result["defaultServingGrams"] = parse_number(row["defaultServingGrams"])
    return result


def validate_bundled_catalog(
    rows: list[dict[str, Any]], catalog: list[dict[str, Any]], findings: list[Finding],
    dedup_exclusions: dict[str, Any], products: dict[str, Any], defaults: dict[str, Any],
) -> None:
    ids = [str(food.get("id", "")) for food in catalog]
    keys = [match_key(str(food.get("name", ""))) for food in catalog]
    for duplicate in sorted(key for key, count in Counter(ids).items() if count > 1):
        _finding(findings, "error", "bundled_duplicate_id", f"Bundled duplicate ID: {duplicate}")
    for duplicate in sorted(key for key, count in Counter(keys).items() if count > 1):
        _finding(
            findings, "error", "bundled_duplicate_match_key",
            f"Bundled duplicate normalized name: {duplicate}",
        )
    barcodes = [str(food["barcode"]) for food in catalog if food.get("barcode")]
    for duplicate in sorted(code for code, count in Counter(barcodes).items() if count > 1):
        _finding(findings, "error", "bundled_duplicate_barcode", f"Bundled duplicate GTIN: {duplicate}")

    bundled_by_id = {food.get("id"): food for food in catalog}
    for row in rows:
        expected = _comparable_csv_row(row)
        actual = bundled_by_id.get(row["id"])
        if actual is None:
            record = products.get(row["id"], defaults.get(row["_source_file"], {}))
            if row["_source_file"] in CURATED_PRODUCT_FILES and record.get("status") == "unverified":
                _finding(findings, "warning", "quarantined_unverified", "Product is kept in source CSV but excluded from the app until verified", row)
                continue
            exclusion = dedup_exclusions.get(row["id"])
            replacement_id = exclusion.get("replacedById") if isinstance(exclusion, dict) else None
            if replacement_id and replacement_id in bundled_by_id:
                _finding(
                    findings, "warning", "allowlisted_dedup",
                    f"CSV row is intentionally replaced by bundled {replacement_id}", row,
                )
            else:
                _finding(findings, "error", "missing_from_bundle", "CSV row is absent from bundled JSON", row)
            continue
        record = products.get(row["id"], defaults.get(row["_source_file"], {}))
        if row["_source_file"] in CURATED_PRODUCT_FILES and record.get("status") == "unverified":
            _finding(findings, "error", "unverified_in_bundle", "Product without an exact source must not ship in the app", row)
        # Replicate deterministic post-build polish (`catalog_polish.py`) when comparing
        # raw CSV rows against the polished bundle so real drift still fails while
        # intentional category inference, trace-macro zero-fills, and shortened names pass.
        expected_for_compare = dict(expected)
        if expected_for_compare.get("category") is None:
            inferred = infer_category(expected_for_compare["name"])
            if inferred is not None:
                expected_for_compare["category"] = inferred
        fill_trace_macros(expected_for_compare)

        for field, expected_value in expected_for_compare.items():
            actual_value = actual.get(field)
            if field == "name" and actual_value != expected_value:
                shortened = short_name(expected_value)
                aliases = actual.get("searchAliases") or []
                if actual_value == shortened and expected_value in aliases:
                    continue
            if actual_value != expected_value:
                _finding(
                    findings, "error", "bundle_value_drift",
                    f"Bundled {field}={actual_value!r}, CSV has {expected_value!r}", row,
                )
        record = products.get(row["id"], {})
        expected_barcode = record.get("barcode") if record.get("status") == "verified" else None
        if actual.get("barcode") != expected_barcode:
            _finding(
                findings, "error", "bundle_barcode_drift",
                f"Bundled barcode={actual.get('barcode')!r}, provenance has {expected_barcode!r}", row,
            )


def _valid_iso_date(value: Any) -> bool:
    try:
        date.fromisoformat(str(value))
    except (TypeError, ValueError):
        return False
    return True


def validate_manifest(
    curated_rows: list[dict[str, Any]], manifest: dict[str, Any],
    findings: list[Finding], require_primary_sources: bool,
) -> tuple[dict[str, int], int]:
    products = manifest.get("products")
    defaults = manifest.get("defaults")
    sources = manifest.get("sources", {})
    if not isinstance(products, dict):
        _finding(findings, "error", "manifest_schema", "manifest.products must be an object")
        products = {}
    if not isinstance(defaults, dict):
        _finding(findings, "error", "manifest_schema", "manifest.defaults must be an object")
        defaults = {}
    if not isinstance(sources, dict):
        _finding(findings, "error", "manifest_schema", "manifest.sources must be an object")
        sources = {}

    row_by_id = {row["id"]: row for row in curated_rows}
    expected_ids = set(row_by_id)
    actual_ids = set(products)
    for stale in sorted(actual_ids - expected_ids):
        _finding(findings, "error", "stale_provenance", f"Manifest references unknown product: {stale}")

    coverage = Counter()
    nutrition_snapshots = 0
    for food_id in sorted(expected_ids):
        row = row_by_id[food_id]
        default = defaults.get(row["_source_file"])
        override = products.get(food_id)
        if not isinstance(default, dict) and not isinstance(override, dict):
            _finding(
                findings, "error", "missing_provenance",
                "Curated product has no provenance record or file default", row,
            )
            continue
        record = dict(default or {})
        record.update(override or {})
        if not isinstance(record, dict):
            _finding(findings, "error", "manifest_record", "Provenance record must be an object", row)
            continue
        status = record.get("status")
        coverage[str(status)] += 1
        if status not in VALID_SOURCE_STATUSES:
            _finding(
                findings, "error", "manifest_status",
                f"status must be one of {sorted(VALID_SOURCE_STATUSES)}, got {status!r}", row,
            )
        checked_at = record.get("checkedAt")
        if not _valid_iso_date(checked_at):
            _finding(findings, "error", "manifest_date", f"Invalid checkedAt date: {checked_at!r}", row)
        source = record.get("source")
        source_ref = record.get("sourceRef")
        if source_ref is not None:
            referenced_source = sources.get(source_ref)
            if not isinstance(referenced_source, dict):
                _finding(
                    findings, "error", "unknown_source_ref",
                    f"Unknown sourceRef: {source_ref!r}", row,
                )
            else:
                source = referenced_source
        if status == "verified":
            if not isinstance(source, dict) or not str(source.get("url", "")).startswith("https://"):
                _finding(
                    findings, "error", "verified_without_source",
                    "verified record requires an HTTPS primary-source URL", row,
                )
            if not record.get("evidence") and not (
                isinstance(source, dict) and source.get("evidence")
            ):
                _finding(
                    findings, "error", "verified_without_evidence",
                    "verified record requires an evidence note", row,
                )
        elif require_primary_sources:
            _finding(
                findings, "error", "primary_source_required",
                f"status is {status!r}; exact primary-source verification is required", row,
            )
        else:
            _finding(
                findings, "warning", "primary_source_gap",
                f"status is {status!r}; values were preserved but are not source-verified", row,
            )
        barcode = record.get("barcode")
        if barcode is not None and not GTIN_RE.fullmatch(str(barcode)):
            _finding(findings, "error", "invalid_barcode", f"Invalid GTIN: {barcode!r}", row)

        nutrition = record.get("nutritionPer100")
        if nutrition is None:
            continue
        if not isinstance(nutrition, dict):
            _finding(
                findings, "error", "source_nutrition_schema",
                "nutritionPer100 must be an object when present", row,
            )
            continue
        nutrition_snapshots += 1
        for field in SOURCE_NUTRITION_COLUMNS:
            if field not in nutrition:
                _finding(
                    findings, "error", "source_nutrition_missing_field",
                    f"nutritionPer100 is missing {field}", row,
                )
                continue
            raw_evidence = nutrition[field]
            evidence_value = parse_number(raw_evidence)
            if raw_evidence is not None and evidence_value is None:
                _finding(
                    findings, "error", "source_nutrition_invalid_number",
                    f"nutritionPer100.{field} is not a finite number: {raw_evidence!r}", row,
                )
                continue
            stored_value = parse_number(row.get(field))
            if evidence_value != stored_value:
                _finding(
                    findings, "error", "provenance_value_drift",
                    f"nutritionPer100.{field}={evidence_value!r}, CSV stores {stored_value!r}", row,
                )
    return dict(coverage), nutrition_snapshots


def run_audit(require_primary_sources: bool = False) -> dict[str, Any]:
    findings: list[Finding] = []
    rows: list[dict[str, Any]] = []
    for path in CSV_SOURCES:
        rows.extend(load_csv_rows(path, findings))
    validate_rows(rows, findings)

    try:
        manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        _finding(findings, "error", "manifest_json", f"Cannot read source manifest: {exc}")
        manifest = {}
    dedup_exclusions = manifest.get("dedupExclusions", {})
    if not isinstance(dedup_exclusions, dict):
        _finding(findings, "error", "manifest_schema", "manifest.dedupExclusions must be an object")
        dedup_exclusions = {}

    try:
        catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        _finding(findings, "error", "catalog_json", f"Cannot read bundled catalog: {exc}")
        catalog = []
    if not isinstance(catalog, list):
        _finding(findings, "error", "catalog_schema", "Bundled catalog root must be an array")
        catalog = []
    validate_bundled_catalog(rows, catalog, findings, dedup_exclusions, manifest.get("products", {}), manifest.get("defaults", {}))
    curated_rows = [
        row for row in rows if row["_source_file"] in CURATED_PRODUCT_FILES
    ]
    coverage, nutrition_snapshots = validate_manifest(
        curated_rows, manifest, findings, require_primary_sources=require_primary_sources,
    )

    severity_counts = Counter(item.severity for item in findings)
    code_counts = Counter(item.code for item in findings)
    return {
        "schemaVersion": 1,
        "auditedAt": str(manifest.get("auditDate", "unknown")),
        "strictPrimarySources": require_primary_sources,
        "summary": {
            "sourceCsvRows": len(rows),
            "curatedProductRows": len(curated_rows),
            "bundledCatalogRows": len(catalog),
            "provenanceCoverage": coverage,
            "nutritionSnapshots": nutrition_snapshots,
            "errors": severity_counts["error"],
            "warnings": severity_counts["warning"],
            "findingCodes": dict(sorted(code_counts.items())),
        },
        "findings": [asdict(item) for item in findings],
    }


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--require-primary-sources", action="store_true",
        help="fail for every curated product not verified against an exact primary source",
    )
    parser.add_argument("--report", type=Path, help="write the full JSON report to this path")
    args = parser.parse_args(list(argv) if argv is not None else None)

    report = run_audit(require_primary_sources=args.require_primary_sources)
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8",
        )
    print(json.dumps(report["summary"], ensure_ascii=False, indent=2))
    return 1 if report["summary"]["errors"] else 0


if __name__ == "__main__":
    sys.exit(main())
