#!/usr/bin/env python3
"""Stage Lidl Austria foods whose official page states complete per-100 values.

This tool deliberately never writes the shared food catalog. Lidl's product
sitemap is the candidate list; pages without explicit kcal and macronutrients
are skipped. Product page numbers are not GTINs.
"""

from __future__ import annotations

import argparse
import csv
import gzip
import html
import json
import re
import threading
import time
import urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import date
from pathlib import Path

from audit_food_catalog import match_key as audit_match_key
from build_generic_foods import match_key as bundle_match_key

ROOT = Path(__file__).resolve().parents[1]
SITEMAP = "https://www.lidl.at/p/export/AT/de/product_sitemap.xml.gz"
CACHE = Path("/private/tmp/gabrielfuel-lidl-cache")
STAGING = ROOT / "scripts/import_staging_lidl.json"
BATCH = ROOT / "scripts/lidl_import_batch_2026-10-05.json"
USER_AGENT = "GabrielFuelCatalogResearch/1.0 (public Lidl AT pages)"
PAGE_ID = re.compile(r"/p(\d+)$")
TAG = re.compile(r"<[^>]+>")
TITLE = re.compile(r"<title>(.*?)</title>", re.I | re.S)
SECTION = re.compile(r"Nährwerte\s*\(pro\s*100\s*(g|ml)\).*?</ul>", re.I | re.S)
LI = re.compile(r"<li[^>]*>(.*?)</li>", re.I | re.S)
NUMBER = re.compile(r"(?<!\w)(\d+(?:[.,]\d+)?)")
LOCK = threading.Lock()
NEXT = 0.0


def clean(value: str) -> str:
    return " ".join(html.unescape(TAG.sub(" ", value)).split())


def fetch(url: str, path: Path) -> str:
    global NEXT
    if path.exists():
        with gzip.open(path, "rt", encoding="utf-8") as stream:
            return stream.read()
    with LOCK:
        delay = max(0.0, NEXT - time.monotonic())
        NEXT = max(NEXT, time.monotonic()) + 0.45
    if delay:
        time.sleep(delay)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=30) as response:
        body = response.read().decode("utf-8")
    path.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(path, "wt", encoding="utf-8") as stream:
        stream.write(body)
    return body


def numeric(value: str) -> float | None:
    if any(mark in value for mark in ("<", "≤", ">", "≥")):
        return None
    match = NUMBER.search(value)
    return float(match.group(1).replace(",", ".")) if match else None


def parse(page: str, url: str) -> tuple[dict, dict] | None:
    match_id = PAGE_ID.search(url)
    match_title = TITLE.search(page)
    if not match_id or not match_title:
        return None
    name = clean(match_title.group(1)).removesuffix(" | Lidl").strip()
    if not 4 <= len(name) <= 110:
        return None
    sections = SECTION.findall(html.unescape(page))
    # The same page can publish regional recipes. Never choose one silently.
    full_sections = re.finditer(SECTION, html.unescape(page))
    parsed_sections = []
    for match in full_sections:
        base_unit = match.group(1).lower()
        values = {}
        for item in LI.findall(match.group(0)):
            label, _, raw = clean(item).partition(":")
            values[label.casefold()] = raw.strip()
        energy = values.get("energie (kj/kcal)", "")
        if "/" not in energy:
            continue
        kcal = numeric(energy.split("/", 1)[1])
        nutrition = {
            "kcal": kcal,
            "protein": numeric(values.get("eiweiss (g)", "")),
            "carbs": numeric(values.get("kohlenhydrate (g)", "")),
            "fat": numeric(values.get("fett (g)", "")),
            "sugar": numeric(values.get("davon zucker (g)", "")),
            "fiber": numeric(values.get("ballaststoffe (g)", "")),
            "salt": numeric(values.get("salz (g)", "")),
        }
        if kcal is None or sum(nutrition[key] is not None for key in ("protein", "carbs", "fat")) < 3:
            continue
        if not 0 <= kcal <= 1000 or any(
            value is not None and not 0 <= value <= 100
            for key, value in nutrition.items() if key != "kcal"
        ):
            continue
        parsed_sections.append((base_unit, nutrition))
    if not parsed_sections or any(entry != parsed_sections[0] for entry in parsed_sections[1:]):
        return None
    base_unit, nutrition = parsed_sections[0]
    food_id = f"br-lidl-{match_id.group(1)}"
    row = {
        "id": food_id, "name": f"Lidl {name}",
        **{key: "" if value is None else value for key, value in nutrition.items()},
        "baseUnit": base_unit, "category": "", "defaultServingName": "",
        "defaultServingGrams": "",
    }
    record = {
        "status": "verified", "checkedAt": date.today().isoformat(), "market": "AT",
        "source": {"kind": "retailer_product_page", "publisher": "Lidl Österreich GmbH",
                   "title": name, "url": url},
        "evidence": "Official Lidl page states these per-100 values. The Lidl page ID is not a GTIN.",
        "nutritionPer100": nutrition,
    }
    return row, record


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=500)
    parser.add_argument("--cache-dir", type=Path, default=CACHE)
    args = parser.parse_args()
    if args.limit <= 0:
        parser.error("--limit must be positive")
    sitemap_path = args.cache_dir / "product_sitemap.xml.gz"
    if sitemap_path.exists():
        raw = sitemap_path.read_bytes()
    else:
        with urllib.request.urlopen(urllib.request.Request(SITEMAP, headers={"User-Agent": USER_AGENT}), timeout=45) as response:
            raw = response.read()
        sitemap_path.parent.mkdir(parents=True, exist_ok=True)
        sitemap_path.write_bytes(raw)
    urls = [entry.text for entry in ET.fromstring(gzip.decompress(raw)).iter()
            if entry.tag.endswith("loc") and entry.text and PAGE_ID.search(entry.text)]
    with (ROOT / "scripts/brands_dach.csv").open(newline="", encoding="utf-8") as stream:
        existing = list(csv.DictReader(stream))
    bundled = json.loads((ROOT / "GabrielFuel/GabrielFuel/Resources/GenericFoods.json").read_text())
    seen_ids = {row["id"] for row in existing}
    seen_bundle = {bundle_match_key(row["name"]) for row in bundled}
    seen_audit = {audit_match_key(row["name"]) for row in existing}
    results = []
    errors = []
    with ThreadPoolExecutor(max_workers=3) as pool:
        futures = {
            pool.submit(fetch, url, args.cache_dir / f"{PAGE_ID.search(url).group(1)}.html.gz"): url
            for url in urls
        }
        for index, future in enumerate(as_completed(futures), 1):
            url = futures[future]
            try:
                found = parse(future.result(), url)
            except Exception as exc:
                errors.append({"url": url, "error": str(exc)})
                continue
            if found:
                results.append(found)
            if index % 100 == 0:
                print(f"Examined {index}/{len(urls)}; {len(results)} pages with complete nutrition", flush=True)
    selected = []
    for row, record in sorted(results, key=lambda item: item[0]["id"]):
        bundle_key, audit_key = bundle_match_key(row["name"]), audit_match_key(row["name"])
        if row["id"] in seen_ids or bundle_key in seen_bundle or audit_key in seen_audit:
            continue
        selected.append((row, record))
        seen_ids.add(row["id"])
        seen_bundle.add(bundle_key)
        seen_audit.add(audit_key)
    selected = selected[:args.limit]
    payload = {
        "source": SITEMAP, "checkedAt": date.today().isoformat(),
        "candidatePages": len(urls), "completeNutritionPages": len(results),
        "fetchErrors": errors, "rows": [row for row, _ in selected],
        "products": {row["id"]: record for row, record in selected},
    }
    STAGING.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n")
    BATCH.write_text(json.dumps({"checkedAt": payload["checkedAt"],
                                 "ids": [row["id"] for row, _ in selected]},
                                ensure_ascii=False, indent=2) + "\n")
    print(f"Staged {len(selected)} new Lidl products from {len(urls)} official pages; "
          f"{len(errors)} fetch errors")
    return 0 if len(selected) >= args.limit else 2


if __name__ == "__main__":
    raise SystemExit(main())
