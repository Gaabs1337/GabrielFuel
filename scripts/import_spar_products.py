#!/usr/bin/env python3
"""Stage sourced SPAR Austria products from its public product-world API.

The script does not mutate the shared catalog. The staging file is reviewed and
merged separately after cross-retailer duplicate and provenance checks.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import threading
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from pathlib import Path

from audit_food_catalog import match_key as audit_match_key
from build_generic_foods import match_key as bundle_match_key

ROOT = Path(__file__).resolve().parents[1]
SITEMAP = "https://www.spar.at/index.sitemap.produktwelt-sitemap.xml"
API = "https://api-scp.spar-ics.com/ecom/pw/v1/product/v2/at/"
OUTPUT = ROOT / "scripts/import_staging_spar.json"
BATCH = ROOT / "scripts/spar_import_batch_2026-10-05.json"
GROUPS = {
    "SPAR": ("spar-qualitaetsmarke-", 150),
    "SPAR Natur*pur": ("spar-natur-pur-", 130),
    "S-BUDGET": ("s-budget-", 100),
    "SPAR PREMIUM": ("spar-premium-", 60),
    "SPAR Veggie/Vital": (("spar-veggie-", "spar-vital-"), 60),
}
ID_RE = re.compile(r"-p(\d{6,14})$")
NUMBER_RE = re.compile(r"(?<![\w])(~|ca\.)?\s*(\d+(?:[.,]\d+)?)\s*(kcal|g)\b", re.I)
RATE_LOCK = threading.Lock()
NEXT_START = 0.0


def fetch(url: str, path: Path, interval: float = 0.4) -> bytes:
    global NEXT_START
    if path.exists():
        return path.read_bytes()
    with RATE_LOCK:
        now = time.monotonic()
        wait = max(0.0, NEXT_START - now)
        NEXT_START = max(now, NEXT_START) + interval
    if wait:
        time.sleep(wait)
    request = urllib.request.Request(url, headers={
        "User-Agent": "GabrielFuelCatalogResearch/1.0",
        "Accept": "application/json, application/xml;q=0.9, */*;q=0.8",
    })
    try:
        with urllib.request.urlopen(request, timeout=25) as response:
            data = response.read()
    except urllib.error.HTTPError as exc:
        if exc.code == 429:
            raise RuntimeError(f"SPAR rate limit reached; Retry-After: {exc.headers.get('Retry-After', 'unknown')} seconds") from exc
        raise
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return data


def parse_number(value: str | None, unit: str) -> float | None:
    if not value or any(token in value for token in ("<", "≤", ">")):
        return None
    match = NUMBER_RE.search(value)
    if not match or match.group(3).lower() != unit:
        return None
    return float(match.group(2).replace(",", "."))


def first_value(field: dict | None) -> str:
    if not isinstance(field, dict):
        return ""
    for item in field.get("values", []):
        value = item.get("valueString")
        if isinstance(value, str) and value:
            return value
    return ""


def parse_product(data: dict, url: str) -> tuple[dict, dict] | None:
    product_id = str(data.get("productId") or "")
    match = ID_RE.search(url)
    if not match or product_id != match.group(1):
        return None
    brand, title = (str(data.get(key) or "").strip() for key in ("name1", "name2"))
    name = " ".join(part for part in (brand, title) if part)
    if not 5 <= len(name) <= 110:
        return None
    nutrition = data.get("nutrition") or {}
    tables = nutrition.get("nutritionTable") or {}
    states = {str(v.get("nutritionGroup")): str(v.get("valueString") or "").casefold()
              for v in (nutrition.get("preparationState") or {}).get("values", [])}
    chosen = None
    unit = None
    for group, table in tables.items():
        basis = first_value(table.get("nutrientBasisQuantity"))
        basis_match = re.fullmatch(r"\s*100(?:[,.]0+)?\s*(g|ml)\s*", basis, re.I)
        if not basis_match:
            continue
        state = states.get(str(group), "")
        if "zubereitet" in state and "unzubereitet" not in state:
            continue
        chosen, unit = table, basis_match.group(1).lower()
        break
    if chosen is None:
        return None
    field_map = {"kcal": ("energyKcal", "kcal"), "protein": ("protein", "g"),
                 "carbs": ("carbohydrates", "g"), "fat": ("fat", "g"),
                 "sugar": ("sugar", "g"), "fiber": ("fiber", "g"),
                 "salt": ("salt", "g")}
    values = {key: parse_number(first_value(chosen.get(source)), value_unit)
              for key, (source, value_unit) in field_map.items()}
    if values["kcal"] is None or not 0 <= values["kcal"] <= 1000:
        return None
    if sum(values[key] is not None for key in ("protein", "carbs", "fat")) < 2:
        return None
    if any(value is not None and not 0 <= value <= 100 for key, value in values.items() if key != "kcal"):
        return None
    row = {"id": f"br-spar-{product_id}", "name": name,
           **{key: "" if value is None else value for key, value in values.items()},
           "baseUnit": unit, "category": "", "defaultServingName": "",
           "defaultServingGrams": ""}
    record = {
        "status": "verified", "checkedAt": date.today().isoformat(), "market": "AT",
        "source": {"kind": "retailer_product_page", "publisher": "SPAR Österreichische Warenhandels-AG",
                   "title": name, "url": url},
        "evidence": "SPAR Produktwelt's official product API exposes these per-100 values. Thresholds are unknown; article IDs are not GTINs.",
        "nutritionPer100": values,
    }
    return row, record


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=500)
    parser.add_argument("--cache-dir", type=Path, default=Path("/private/tmp/gabrielfuel-spar-cache"))
    args = parser.parse_args()
    if not 1 <= args.limit <= 500:
        parser.error("--limit must be 1..500")
    sitemap = fetch(SITEMAP, args.cache_dir / "sitemap.xml")
    urls = [element.text for element in ET.fromstring(sitemap).iter()
            if element.tag.endswith("loc") and element.text and ID_RE.search(element.text)]
    existing = json.loads((ROOT / "GabrielFuel/GabrielFuel/Resources/GenericFoods.json").read_text())
    seen_keys = {bundle_match_key(item["name"]) for item in existing}
    with (ROOT / "scripts/brands_dach.csv").open(newline="", encoding="utf-8") as stream:
        existing_rows = list(csv.DictReader(stream))
    seen_audit_keys = {audit_match_key(item["name"]) for item in existing_rows}
    seen_ids = {item["id"] for item in existing_rows}
    candidates: dict[str, list[str]] = defaultdict(list)
    for url in urls:
        slug = url.rsplit("/", 1)[-1]
        for group, (prefix, _) in GROUPS.items():
            prefixes = (prefix,) if isinstance(prefix, str) else prefix
            if slug.startswith(prefixes):
                candidates[group].append(url)
                break
    staged = []
    counts = defaultdict(int)
    examined = 0

    def take(group: str, target: int) -> None:
        nonlocal examined
        with ThreadPoolExecutor(max_workers=4) as pool:
            urls_for_group = candidates[group]
            offset = 0
            while counts[group] < target and len(staged) < args.limit and offset < len(urls_for_group):
                batch = urls_for_group[offset:offset + 24]
                offset += len(batch)
                jobs = []
                for url in batch:
                    product_id = ID_RE.search(url).group(1)
                    if f"br-spar-{product_id}" in seen_ids:
                        continue
                    path = args.cache_dir / f"{product_id}.json"
                    jobs.append((url, pool.submit(fetch, API + product_id, path)))
                for url, future in jobs:
                    examined += 1
                    try:
                        parsed = parse_product(json.loads(future.result()), url)
                    except RuntimeError:
                        raise
                    except Exception as exc:
                        print(f"Skipped {url}: {exc}")
                        continue
                    if parsed is None:
                        continue
                    row, record = parsed
                    key, audit_key = bundle_match_key(row["name"]), audit_match_key(row["name"])
                    if row["id"] in seen_ids or key in seen_keys or audit_key in seen_audit_keys:
                        continue
                    seen_ids.add(row["id"])
                    seen_keys.add(key)
                    seen_audit_keys.add(audit_key)
                    staged.append({"row": row, "record": record})
                    counts[group] += 1
                    if len(staged) % 50 == 0:
                        print(f"Staged {len(staged)}/{args.limit} after {examined} API products", flush=True)
                    if counts[group] >= target or len(staged) >= args.limit:
                        break

    for group, (_, quota) in GROUPS.items():
        take(group, min(quota, args.limit - len(staged)) + counts[group])
    if len(staged) < args.limit:
        for group in GROUPS:
            take(group, counts[group] + args.limit - len(staged))
            if len(staged) == args.limit:
                break
    if len(staged) != args.limit:
        print(f"Only {len(staged)} verified products after {examined} API products; wrote nothing")
        return 1
    OUTPUT.write_text(json.dumps(staged, ensure_ascii=False, indent=2) + "\n")
    BATCH.write_text(json.dumps({"importDate": date.today().isoformat(), "source": SITEMAP,
                                 "api": API, "count": len(staged), "selection": counts,
                                 "ids": [item["row"]["id"] for item in staged]},
                                ensure_ascii=False, indent=2) + "\n")
    print(f"Staged {len(staged)} verified SPAR products from {examined} API products: {dict(counts)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
