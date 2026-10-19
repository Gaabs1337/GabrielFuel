#!/usr/bin/env python3
"""Import a reviewed batch of BILLA products from its public sitemap and pages.

The committed CSV and source manifest remain the source of truth. This helper
only appends products whose current official page exposes a per-100 nutrition
table. It writes both files atomically after finding the requested exact count.
No retailer article number is treated as a barcode.

Usage:
    python3 scripts/import_billa_products.py --limit 20             # inspect
    python3 scripts/import_billa_products.py --limit 500 --apply    # append
"""

from __future__ import annotations

import argparse
import csv
import gzip
import html
import io
import json
import re
import sys
import threading
import time
import urllib.request
import xml.etree.ElementTree as ET
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from pathlib import Path

from audit_food_catalog import match_key as audit_match_key
from build_generic_foods import match_key as bundle_match_key

ROOT = Path(__file__).resolve().parents[1]
BRANDS = ROOT / "scripts/brands_dach.csv"
MANIFEST = ROOT / "scripts/food_catalog_sources.json"
CATALOG = ROOT / "GabrielFuel/GabrielFuel/Resources/GenericFoods.json"
SITEMAP = "https://shop.billa.at/sitemap.xml"
USER_AGENT = "GabrielFuelCatalogResearch/1.0 (source: BILLA public product pages)"
BRAND_PREFIXES = {
    "clever": ("clever-",),
    "billa": ("billa-",),
    "ja": ("ja-natuerlich-",),
    "vegavita": ("vegavita-",),
    "noem": ("noem-",),
    "sport": (
        "esn-", "more-", "barebells-", "ehrmann-", "yfood-", "koro-",
        "multipower-", "power-system-", "isostar-", "alpro-", "manner-",
    ),
}
QUOTAS = {"clever": 160, "billa": 160, "ja": 75,
          "vegavita": 35, "noem": 30, "sport": 40}
TABLE_RE = re.compile(
    r'<table\b[^>]*class="[^"]*ws-product-detail-nutrition-table[^"]*"[^>]*>(.*?)</table>',
    re.IGNORECASE | re.DOTALL,
)
ROW_RE = re.compile(r"<tr\b[^>]*>(.*?)</tr>", re.IGNORECASE | re.DOTALL)
TH_RE = re.compile(r"<th\b[^>]*>(.*?)</th>", re.IGNORECASE | re.DOTALL)
TD_RE = re.compile(r"<td\b[^>]*>(.*?)</td>", re.IGNORECASE | re.DOTALL)
TAG_RE = re.compile(r"<[^>]+>")
TITLE_RE = re.compile(r"<h1\b[^>]*>(.*?)</h1>", re.IGNORECASE | re.DOTALL)
ARTICLE_RE = re.compile(r"-(\d{7,8})$")
RATE_LOCK = threading.Lock()
NEXT_START = 0.0


def plain(value: str) -> str:
    return " ".join(html.unescape(TAG_RE.sub(" ", value)).split())


def fetch(url: str, cache: Path, *, interval: float = 0.35) -> str:
    global NEXT_START
    if cache.exists():
        with gzip.open(cache, "rt", encoding="utf-8") as stream:
            return stream.read()
    with RATE_LOCK:
        now = time.monotonic()
        delay = max(0, NEXT_START - now)
        NEXT_START = max(now, NEXT_START) + interval
    if delay:
        time.sleep(delay)
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=25) as response:
        body = response.read().decode("utf-8")
    cache.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(cache, "wt", encoding="utf-8") as stream:
        stream.write(body)
    return body


def nutrition_number(raw: str, unit: str = "g") -> float | None:
    value = plain(raw)
    # A threshold is not an exact amount: do not turn <0.5 g into 0.5 g.
    if "<" in value or "≤" in value:
        return None
    match = re.search(r"(?<!\w)~?\s*(\d+(?:[.,]\d+)?)\s*" + unit + r"\b", value, re.I)
    if not match:
        return None
    return float(match.group(1).replace(",", "."))


def parse_product(page: str, url: str) -> tuple[dict, dict] | None:
    title_match = TITLE_RE.search(page)
    article_match = ARTICLE_RE.search(url)
    if not title_match or not article_match:
        return None
    name = plain(title_match.group(1))
    if len(name) < 4 or len(name) > 110:
        return None
    nutrition = None
    unit = None
    for table in TABLE_RE.findall(page):
        # Only unprepared per-100 values; portions and prepared values vary.
        header = plain(table.split("<tbody", 1)[0])
        if "100 Gramm" in header:
            unit = "g"
        elif "100 Milliliter" in header:
            unit = "ml"
        else:
            continue
        if "Zubereitet" in header and "Unzubereitet" not in header:
            continue
        values: dict[str, str] = {}
        for row in ROW_RE.findall(table):
            labels, cells = TH_RE.findall(row), TD_RE.findall(row)
            if labels and cells:
                values[plain(labels[0]).casefold()] = cells[0]
        energy = plain(values.get("energie", ""))
        kcal_match = re.search(r"~?\s*(\d+(?:[.,]\d+)?)\s*kcal\b", energy, re.I)
        if not kcal_match:
            continue
        kcal = float(kcal_match.group(1).replace(",", "."))
        nutrition = {
            "kcal": kcal,
            "protein": nutrition_number(values.get("eiweiss", "")),
            "carbs": nutrition_number(values.get("kohlenhydrate", "")),
            "fat": nutrition_number(values.get("fett", "")),
            "sugar": nutrition_number(values.get("davon zucker", "")),
            "fiber": nutrition_number(values.get("ballaststoffe", "")),
            "salt": nutrition_number(values.get("salz", "")),
        }
        break
    if nutrition is None:
        return None
    macros = [nutrition[key] for key in ("protein", "carbs", "fat")]
    if sum(value is not None for value in macros) < 2:
        return None
    if not 0 <= nutrition["kcal"] <= 1000:
        return None
    if any(value is not None and not 0 <= value <= 100
           for key, value in nutrition.items() if key != "kcal"):
        return None
    article = article_match.group(1)
    food_id = f"br-billa-{article}"
    # Leave named portions unset. The app's base-unit picker opens at 100 g/ml;
    # inventing a named "100 g" serving would display the awkward "1 100 g".
    row = {
        "id": food_id, "name": name,
        **{key: "" if value is None else value for key, value in nutrition.items()},
        "baseUnit": unit, "category": "",
        "defaultServingName": "",
        "defaultServingGrams": "",
    }
    record = {
        "status": "verified", "checkedAt": date.today().isoformat(), "market": "AT",
        "source": {
            "kind": "retailer_product_page", "publisher": "BILLA AG",
            "title": name, "url": url,
        },
        "evidence": "Current BILLA variant lists these per-100 values. Threshold values (<) are unknown; no retailer article number is treated as a GTIN.",
        "nutritionPer100": nutrition,
    }
    return row, record


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=500)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--cache-dir", type=Path, default=Path("/private/tmp/gabrielfuel-billa-cache"))
    args = parser.parse_args()
    if not 1 <= args.limit <= 1000:
        parser.error("--limit must be between 1 and 1000")

    sitemap = fetch(SITEMAP, args.cache_dir / "sitemap.xml.gz")
    urls = [element.text for element in ET.fromstring(sitemap).iter()
            if element.tag.endswith("loc") and element.text and "/produkte/" in element.text]
    groups: dict[str, list[str]] = defaultdict(list)
    for url in urls:
        slug = url.rsplit("/", 1)[-1]
        for group, prefixes in BRAND_PREFIXES.items():
            if slug.startswith(prefixes):
                groups[group].append(url)
                break

    with BRANDS.open(newline="", encoding="utf-8") as stream:
        reader = csv.DictReader(stream)
        fieldnames = reader.fieldnames
        existing_rows = list(reader)
    manifest = json.loads(MANIFEST.read_text())
    bundled = json.loads(CATALOG.read_text())
    seen_ids = {row["id"] for row in existing_rows}
    seen_bundle_keys = {bundle_match_key(row["name"]) for row in bundled}
    seen_audit_keys = {audit_match_key(row["name"]) for row in existing_rows}
    selected: list[tuple[dict, dict]] = []
    group_counts: dict[str, int] = defaultdict(int)
    examined = 0

    def take_from(group: str, target: int) -> None:
        nonlocal examined
        candidates = groups[group]
        offset = 0
        with ThreadPoolExecutor(max_workers=4) as pool:
            while group_counts[group] < target and len(selected) < args.limit and offset < len(candidates):
                batch = candidates[offset:offset + 24]
                offset += len(batch)
                jobs = []
                for url in batch:
                    article = ARTICLE_RE.search(url)
                    if not article or f"br-billa-{article.group(1)}" in seen_ids:
                        continue
                    cache = args.cache_dir / f"{article.group(1)}.html.gz"
                    jobs.append((url, pool.submit(fetch, url, cache)))
                for url, future in jobs:
                    examined += 1
                    try:
                        parsed = parse_product(future.result(), url)
                    except Exception as exc:
                        print(f"Skipped fetch {url}: {exc}", file=sys.stderr)
                        continue
                    if parsed is None:
                        continue
                    row, record = parsed
                    key, audit_key = bundle_match_key(row["name"]), audit_match_key(row["name"])
                    if row["id"] in seen_ids or key in seen_bundle_keys or audit_key in seen_audit_keys:
                        continue
                    seen_ids.add(row["id"])
                    seen_bundle_keys.add(key)
                    seen_audit_keys.add(audit_key)
                    selected.append((row, record))
                    group_counts[group] += 1
                    if len(selected) % 50 == 0:
                        print(f"Selected {len(selected)}/{args.limit} after {examined} pages", flush=True)
                    if group_counts[group] >= target or len(selected) >= args.limit:
                        break

    if args.limit == 500:
        for group, target in QUOTAS.items():
            take_from(group, target)
        if len(selected) < args.limit:
            for group in ("clever", "billa", "ja", "vegavita", "noem", "sport"):
                take_from(group, group_counts[group] + (args.limit - len(selected)))
                if len(selected) == args.limit:
                    break
    else:
        take_from("clever", args.limit)
    if len(selected) != args.limit:
        print(f"Found only {len(selected)} qualifying new products after {examined} pages; wrote nothing", file=sys.stderr)
        return 1

    print(f"Selected exactly {len(selected)} products from {dict(group_counts)} after {examined} pages")
    for row, _ in selected[:min(10, len(selected))]:
        print(f"  {row['name']} — {row['kcal']} kcal / 100 {row['baseUnit']}")
    if not args.apply:
        print("Dry run; no repository files changed")
        return 0

    csv_buffer = io.StringIO(newline="")
    writer = csv.DictWriter(csv_buffer, fieldnames=fieldnames, lineterminator="\n")
    for row, record in selected:
        writer.writerow(row)
        manifest["products"][row["id"]] = record
    csv_tmp = BRANDS.with_suffix(".csv.tmp")
    manifest_tmp = MANIFEST.with_suffix(".json.tmp")
    csv_tmp.write_text(BRANDS.read_text(encoding="utf-8").rstrip("\n") + "\n"
                       + csv_buffer.getvalue(), encoding="utf-8")
    manifest_tmp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    csv_tmp.replace(BRANDS)
    manifest_tmp.replace(MANIFEST)
    print(f"Appended {len(selected)} products and source snapshots")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
