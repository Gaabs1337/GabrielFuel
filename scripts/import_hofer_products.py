#!/usr/bin/env python3
"""Stage verified HOFER Zurück zum Ursprung foods from its official site.

This importer never changes the shared catalog. It writes a JSON staging file
for review and merge. Only explicit per-100 nutrition values are copied; a
retailer SKU is not a barcode and is used only for a stable local ID.
"""

from __future__ import annotations

import argparse
import csv
import gzip
import json
import re
import threading
import time
import urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from pathlib import Path

from audit_food_catalog import match_key as audit_match_key
from build_generic_foods import match_key as bundle_match_key

ROOT = Path(__file__).resolve().parents[1]
BASE = "https://www.zurueckzumursprung.at"
SITEMAP = BASE + "/sitemap.xml"
STAGING = ROOT / "scripts/import_staging_hofer.json"
BATCH = ROOT / "scripts/hofer_import_batch_2026-10-05.json"
BRANDS = ROOT / "scripts/brands_dach.csv"
CATALOG = ROOT / "GabrielFuel/GabrielFuel/Resources/GenericFoods.json"
USER_AGENT = "GabrielFuelCatalogResearch/1.0 (official HOFER brand product pages)"
LD_RE = re.compile(r'<script[^>]*type="application/ld\+json"[^>]*>(.*?)</script>', re.S | re.I)
NUM_RE = re.compile(r"(?<!\w)(\d+(?:[.,]\d+)?)\s*g\b", re.I)
KCAL_RE = re.compile(r"(?<!\w)(\d+(?:[.,]\d+)?)\s*kcal\b", re.I)
RATE_LOCK = threading.Lock()
NEXT_START = 0.0


def fetch(url: str, cache: Path, *, interval: float = 0.6) -> str:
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
    with urllib.request.urlopen(request, timeout=30) as response:
        body = response.read().decode("utf-8")
    cache.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(cache, "wt", encoding="utf-8") as stream:
        stream.write(body)
    return body


def sitemap_product_urls(cache: Path) -> list[str]:
    index = ET.fromstring(fetch(SITEMAP, cache / "index.xml.gz"))
    nested = [node.text for node in index.iter()
              if node.tag.endswith("loc") and node.text and "sitemap=products" in node.text]
    urls = []
    for position, url in enumerate(nested):
        tree = ET.fromstring(fetch(url, cache / f"products-{position}.xml.gz"))
        urls.extend(node.text for node in tree.iter()
                    if node.tag.endswith("loc") and node.text and "/produkte/" in node.text)
    return sorted(set(urls))


def grams(text: str) -> float | None:
    if "<" in text or "≤" in text:
        return None
    match = NUM_RE.search(text)
    return float(match.group(1).replace(",", ".")) if match else None


def parse_product(page: str, url: str, checked_at: str) -> tuple[dict, dict] | None:
    for match in LD_RE.finditer(page):
        try:
            block = json.loads(match.group(1))
        except json.JSONDecodeError:
            continue
        nodes = block.get("@graph", [block]) if isinstance(block, dict) else block
        for product in nodes:
            if not isinstance(product, dict) or product.get("@type") != "Product":
                continue
            if product.get("url", "").rstrip("/") != url.rstrip("/"):
                continue
            if product.get("brand", {}).get("name", "").casefold() != "zurück zum ursprung":
                continue
            sku, name = str(product.get("sku", "")), str(product.get("name", "")).strip()
            if not sku.isdigit() or not 4 <= len(name) <= 110:
                continue
            props: dict[str, str] = {}
            units: set[str] = set()
            conflicting_supplier_values = False
            for prop in product.get("additionalProperty", []):
                label, value = str(prop.get("name", "")), str(prop.get("value", ""))
                m = re.match(r"Nährwert pro Menge \(100\s*(g|ml)\):\s*(.*?)\s*-\s*", label, re.I)
                if m:
                    units.add(m.group(1).lower())
                    key = m.group(2).casefold()
                    if key in props and props[key] != value:
                        conflicting_supplier_values = True
                    props[key] = value
            if len(units) != 1 or conflicting_supplier_values:
                continue
            unit = units.pop()
            energy = props.get("brennwert", "")
            kcal_match = KCAL_RE.search(energy)
            if not kcal_match:
                continue
            kcal = float(kcal_match.group(1).replace(",", "."))
            nutrition = {"kcal": kcal, "protein": None, "carbs": None, "fat": None,
                         "sugar": None, "fiber": None, "salt": None}
            for label, value in props.items():
                first = grams(value.split("/", 1)[0])
                if label.startswith("eiweiß") or label.startswith("eiweiss"):
                    nutrition["protein"] = first
                elif label.startswith("kohlenhydrate"):
                    nutrition["carbs"] = first
                    if "zucker" in label and "/" in value:
                        nutrition["sugar"] = grams(value.split("/", 1)[1])
                elif label.startswith("fett"):
                    nutrition["fat"] = first
                elif label.startswith("ballaststoffe"):
                    nutrition["fiber"] = first
                elif label.startswith("salz"):
                    nutrition["salt"] = first
                elif label.startswith("zucker"):
                    nutrition["sugar"] = first
            if not 0 <= kcal <= 1000:
                continue
            if sum(nutrition[key] is not None for key in ("protein", "carbs", "fat")) < 2:
                continue
            if any(value is not None and not 0 <= value <= 100
                   for key, value in nutrition.items() if key != "kcal"):
                continue
            # Alcohol energy cannot be recovered from the three macronutrients.
            # This parser accepts an alcoholic product only with explicit kcal.
            full_name = f"Zurück zum Ursprung {name}"
            row = {"id": f"br-hofer-zzu-{sku}", "name": full_name,
                   **{key: "" if value is None else value for key, value in nutrition.items()},
                   "baseUnit": unit, "category": "", "defaultServingName": "",
                   "defaultServingGrams": ""}
            record = {"status": "verified", "checkedAt": checked_at, "market": "AT",
                      "source": {"kind": "manufacturer_product_page", "publisher": "Zurück zum Ursprung / HOFER KG",
                                 "title": name, "url": url},
                      "evidence": "Official brand page JSON-LD explicitly lists per-100 nutrition values for this product. Local SKU is not treated as a GTIN.",
                      "nutritionPer100": nutrition}
            return row, record
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache-dir", type=Path, default=Path("/private/tmp/gabrielfuel-hofer-cache"))
    parser.add_argument("--output", type=Path, default=STAGING)
    parser.add_argument("--workers", type=int, default=4)
    args = parser.parse_args()
    if not 1 <= args.workers <= 8:
        parser.error("--workers must be 1..8")
    urls = sitemap_product_urls(args.cache_dir)
    with BRANDS.open(newline="", encoding="utf-8") as stream:
        existing = list(csv.DictReader(stream))
    bundled = json.loads(CATALOG.read_text(encoding="utf-8"))
    seen_ids = {row["id"] for row in existing}
    seen_audit = {audit_match_key(row["name"]) for row in existing}
    seen_bundle = {bundle_match_key(row["name"]) for row in bundled}
    selected: list[tuple[dict, dict]] = []
    failures: list[dict[str, str]] = []
    checked_at = date.today().isoformat()

    def job(item: tuple[int, str]):
        index, url = item
        try:
            return index, url, parse_product(fetch(url, args.cache_dir / f"product-{index}.html.gz"), url, checked_at), None
        except Exception as exc:
            return index, url, None, str(exc)

    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        for index, url, parsed, error in pool.map(job, enumerate(urls)):
            if error:
                failures.append({"url": url, "error": error})
            if not parsed:
                continue
            row, record = parsed
            key, audit_key = bundle_match_key(row["name"]), audit_match_key(row["name"])
            if row["id"] in seen_ids or key in seen_bundle or audit_key in seen_audit:
                continue
            seen_ids.add(row["id"])
            seen_bundle.add(key)
            seen_audit.add(audit_key)
            selected.append(parsed)
            if len(selected) % 50 == 0:
                print(f"Selected {len(selected)} verified HOFER foods", flush=True)

    payload = {"source": SITEMAP, "checkedAt": checked_at, "sitemapProductUrls": len(urls),
               "accepted": len(selected), "fetchFailures": failures,
               "rows": [row for row, _ in selected],
               "records": {row["id"]: record for row, record in selected}}
    args.output.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if args.output == STAGING:
        BATCH.write_text(json.dumps({"source": SITEMAP, "checkedAt": checked_at,
                                     "count": len(selected),
                                     "ids": [row["id"] for row, _ in selected]},
                                    ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Staged {len(selected)} verified products from {len(urls)} official pages; {len(failures)} fetch failures")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
