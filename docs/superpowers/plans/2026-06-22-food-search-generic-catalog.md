# Food Search Generic-Catalog & Reranking — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make plain staple foods ("Banane") resolve instantly, offline, and correctly as the #1 search result, while making remote search fast and the whole results list seamless (no source badges).

**Architecture:** Add a bundled, curated generic-food catalog (from BLS 4.0) searched in-memory; swap OFF's slow legacy endpoint for Search-a-licious (legacy kept as fallback); rerank a merged candidate pool (catalog + local SwiftData + OFF) with a pure, unit-tested ranker; render local-first into one seamless ranked list.

**Tech Stack:** Swift / SwiftUI / SwiftData (iOS 26 simulator), XCTest, Python 3 + openpyxl (offline build pipeline).

**Spec:** `docs/superpowers/specs/2026-06-22-food-search-generic-catalog-design.md`

**Conventions for every task:**
- All `xcodebuild`/`git` commands run from the repo's `GabrielFuel/` directory (where `GabrielFuel.xcodeproj` lives) unless stated otherwise.
- Test command (used throughout):
  ```bash
  xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    -only-testing:GabrielFuelTests/<TestClass>
  ```
  Drop `-only-testing` to run the whole suite. New test files must be added to the `GabrielFuelTests` target in Xcode (or they won't compile/run) — see Task 0.
- New Swift source files must be added to the `GabrielFuel` app target. `GenericFoods.json` must be added to the app target as a **bundle resource** (Target Membership → GabrielFuel, appears under "Copy Bundle Resources").
- Branch is already `feature/food-search-generic-catalog`. Commit after every task.

---

## File Structure

**Create:**
- `GabrielFuel/GabrielFuel/Helpers/FoodTextNormalizer.swift` — German-aware text normalization (umlaut folding, plural stripping, tokenization). Pure.
- `GabrielFuel/GabrielFuel/Models/GenericFood.swift` — value type for a catalog food. Pure, `Decodable`.
- `GabrielFuel/GabrielFuel/Models/SearchResult.swift` — unified search-result enum (`.generic/.local/.off`).
- `GabrielFuel/GabrielFuel/Services/GenericFoodCatalog.swift` — loads `GenericFoods.json` into memory, synchronous search.
- `GabrielFuel/GabrielFuel/Services/FoodSearchRanker.swift` — pure scoring + candidate model.
- `GabrielFuel/GabrielFuel/Resources/GenericFoods.json` — committed catalog artifact (bootstrap core + BLS-expanded).
- `scripts/build_generic_foods.py` — offline build pipeline (BLS xlsx → JSON).
- `scripts/generic_foods_core.csv` — hand-curated bootstrap rows (source of truth for the core staples, incl. all golden-query foods).
- Test files: `FoodTextNormalizerTests.swift`, `GenericFoodCatalogTests.swift`, `FoodSearchRankerTests.swift`, `OFFSearchParsingTests.swift`.

**Modify:**
- `GabrielFuel/GabrielFuel/Models/FoodItem.swift` — add `FoodSource.generic`, `FoodItem.catalogId`.
- `GabrielFuel/GabrielFuel/Services/OpenFoodFactsService.swift` — Search-a-licious endpoint + ranking signals + User-Agent + throttle.
- `GabrielFuel/GabrielFuel/ViewModels/FoodDatabaseViewModel.swift` — catalog injection, merged local-first search, dedup, `createFoodItem(from: GenericFood)`.
- `GabrielFuel/GabrielFuel/Views/Home/AddFoodSheet.swift` — unified `SearchResultRow`, single "Treffer" list, category icon.
- `GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift` — data-source attribution.
- `GabrielFuelTests/AuditRegressionTests.swift` — update `FoodSource` stability lock.

---

## Task 0: Verify baseline (build + tests green)

**Files:** none (sanity gate).

- [ ] **Step 1: Confirm the simulator name exists**

Run: `xcrun simctl list devices available | grep -i "iPhone 17"`
Expected: at least one "iPhone 17" device. If not, substitute an available device name in every `-destination` below.

- [ ] **Step 2: Run the full existing suite to confirm a green baseline**

Run (from `GabrielFuel/`):
```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel \
  -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -20
```
Expected: `** TEST SUCCEEDED **` (README notes ~52 tests green, 1 skipped). If red, stop and report — do not build on a broken baseline.

---

## Task 1: German text normalization (`FoodTextNormalizer`)

Pure foundation used by both the catalog index and the ranker. TDD.

**Files:**
- Create: `GabrielFuel/GabrielFuel/Helpers/FoodTextNormalizer.swift`
- Test: `GabrielFuelTests/FoodTextNormalizerTests.swift`

- [ ] **Step 1: Add both files to their targets**

Create empty `FoodTextNormalizer.swift` (app target) and `FoodTextNormalizerTests.swift` (test target) in Xcode so they compile. Verify membership in the File Inspector.

- [ ] **Step 2: Write the failing test**

`GabrielFuelTests/FoodTextNormalizerTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class FoodTextNormalizerTests: XCTestCase {
    func test_lowercases_trims_and_folds_umlauts() {
        XCTAssertEqual(FoodTextNormalizer.normalize("  Äpfel "), "aepfel")
        XCTAssertEqual(FoodTextNormalizer.normalize("Müsli"), "muesli")
        XCTAssertEqual(FoodTextNormalizer.normalize("WEISSWURST"), "weisswurst")
    }

    func test_strips_german_plural_suffix() {
        // Plural forms collapse to a shared key so "Bananen" matches "Banane".
        XCTAssertEqual(FoodTextNormalizer.matchKey("Bananen"), FoodTextNormalizer.matchKey("Banane"))
        XCTAssertEqual(FoodTextNormalizer.matchKey("Äpfel"), FoodTextNormalizer.matchKey("Apfel"))
    }

    func test_tokenizes_on_spaces_and_punctuation() {
        XCTAssertEqual(FoodTextNormalizer.tokens("Chiquita-Banane, Bio"), ["chiquita", "banane", "bio"])
    }
}
```

- [ ] **Step 3: Run test to verify it fails**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/FoodTextNormalizerTests`
Expected: FAIL — `FoodTextNormalizer` undefined.

- [ ] **Step 4: Implement**

`GabrielFuel/GabrielFuel/Helpers/FoodTextNormalizer.swift`:
```swift
import Foundation

/// German-aware normalization for food-search matching. Pure & deterministic.
enum FoodTextNormalizer {
    /// Lowercase, trim, fold umlauts/ß to ASCII digraphs. Keeps letters/digits/spaces.
    static func normalize(_ s: String) -> String {
        let folded = s.lowercased()
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
        let cleaned = folded.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) { return Character(scalar) }
            return " "
        }
        return String(cleaned)
            .split(separator: " ")
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Split normalized text into tokens.
    static func tokens(_ s: String) -> [String] {
        normalize(s).split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    /// A single-token match key with a trailing German plural suffix stripped
    /// ("bananen" -> "banane", "aepfel" stays — handled via the irregular map).
    /// Only meaningful for single-word foods; multi-word names use token matching.
    static func matchKey(_ s: String) -> String {
        let n = normalize(s)
        if let irregular = irregularSingulars[n] { return irregular }
        // Strip common plural suffixes, shortest-safe order.
        for suffix in ["en", "n", "e", "s"] where n.count > suffix.count + 2 && n.hasSuffix(suffix) {
            return String(n.dropLast(suffix.count))
        }
        return n
    }

    /// German umlaut-plural irregulars we care about for staples.
    private static let irregularSingulars: [String: String] = [
        "aepfel": "apfel"   // Äpfel -> Apfel
    ]
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/FoodTextNormalizerTests`
Expected: PASS. (If `matchKey("Banane")` drops to "banan" via the "e" suffix rule, that's fine — both "Bananen" and "Banane" must produce the *same* key; the test asserts equality, not a specific string.)

- [ ] **Step 6: Commit**

```bash
git add GabrielFuel/GabrielFuel/Helpers/FoodTextNormalizer.swift GabrielFuelTests/FoodTextNormalizerTests.swift
git commit -m "feat(search): German-aware text normalizer for food matching"
```

---

## Task 2: GenericFood model + bootstrap JSON + catalog loader

**Files:**
- Create: `GabrielFuel/GabrielFuel/Models/GenericFood.swift`
- Create: `GabrielFuel/GabrielFuel/Resources/GenericFoods.json`
- Create: `GabrielFuel/GabrielFuel/Services/GenericFoodCatalog.swift`
- Test: `GabrielFuelTests/GenericFoodCatalogTests.swift`

- [ ] **Step 1: Define the model**

`GabrielFuel/GabrielFuel/Models/GenericFood.swift`:
```swift
import Foundation

/// One curated generic food (raw staple) shipped in the bundled catalog.
/// Per-100 (g or ml) nutrition base, mirroring FoodItem's canonical base.
struct GenericFood: Decodable, Identifiable, Equatable {
    let id: String            // stable catalog id (BLS SBLS code or "core-<slug>")
    let name: String          // German display name, e.g. "Banane"
    let kcal: Double          // per 100 g/ml
    let protein: Double?
    let carbs: Double?
    let fat: Double?
    let sugar: Double?
    let fiber: Double?
    let salt: Double?
    let baseUnit: String      // "g" or "ml"
    let category: String?     // coarse category, e.g. "fruit" (drives icon + genericness boost)
    let defaultServingName: String?   // e.g. "Stück"
    let defaultServingGrams: Double?  // grams for one default serving, e.g. 120

    /// NOVA-equivalent: catalog foods are raw/minimally processed → always group 1.
    var novaGroup: Int { 1 }
}
```

- [ ] **Step 2: Create the bootstrap catalog JSON**

`GabrielFuel/GabrielFuel/Resources/GenericFoods.json` — committed core staples. **Must include every golden-query food** (banane, apfel, ei, reis, magerquark, haferflocken, hähnchenbrust). Seed with reliable per-100g values; the build script (Task 3) later expands this. Add it to the app target as a bundle resource.
```json
[
  {"id":"core-banane","name":"Banane","kcal":89,"protein":1.1,"carbs":20.0,"fat":0.3,"sugar":12.2,"fiber":2.6,"salt":0.0,"baseUnit":"g","category":"fruit","defaultServingName":"Stück","defaultServingGrams":120},
  {"id":"core-apfel","name":"Apfel","kcal":52,"protein":0.3,"carbs":14.0,"fat":0.2,"sugar":10.4,"fiber":2.4,"salt":0.0,"baseUnit":"g","category":"fruit","defaultServingName":"Stück","defaultServingGrams":150},
  {"id":"core-ei","name":"Ei","kcal":155,"protein":13.0,"carbs":1.1,"fat":11.0,"sugar":1.1,"fiber":0.0,"salt":0.3,"baseUnit":"g","category":"egg","defaultServingName":"Stück","defaultServingGrams":58},
  {"id":"core-reis-gekocht","name":"Reis, gekocht","kcal":130,"protein":2.7,"carbs":28.0,"fat":0.3,"sugar":0.1,"fiber":0.4,"salt":0.0,"baseUnit":"g","category":"grain","defaultServingName":"Portion","defaultServingGrams":150},
  {"id":"core-magerquark","name":"Magerquark","kcal":67,"protein":12.0,"carbs":4.0,"fat":0.2,"sugar":4.0,"fiber":0.0,"salt":0.1,"baseUnit":"g","category":"dairy","defaultServingName":"Becher","defaultServingGrams":250},
  {"id":"core-haferflocken","name":"Haferflocken","kcal":372,"protein":13.5,"carbs":58.7,"fat":7.0,"sugar":0.7,"fiber":10.0,"salt":0.0,"baseUnit":"g","category":"grain","defaultServingName":"Portion","defaultServingGrams":50},
  {"id":"core-haehnchenbrust","name":"Hähnchenbrust","kcal":108,"protein":23.0,"carbs":0.0,"fat":1.8,"sugar":0.0,"fiber":0.0,"salt":0.1,"baseUnit":"g","category":"meat","defaultServingName":"Portion","defaultServingGrams":150}
]
```
> Note: this 7-row bootstrap is the minimum to make tests green and the app useful offline on day one. Reaching the spec's ~1,500 requires running Task 3 against the downloaded BLS file; that is a documented follow-up, not a blocker for shipping Layer A.

- [ ] **Step 3: Write the failing test**

`GabrielFuelTests/GenericFoodCatalogTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class GenericFoodCatalogTests: XCTestCase {
    func test_bundled_catalog_loads_and_is_valid() {
        let all = GenericFoodCatalog.shared.all
        XCTAssertGreaterThanOrEqual(all.count, 7)
        for food in all {
            XCTAssertFalse(food.name.isEmpty)
            XCTAssertGreaterThan(food.kcal, 0)
            XCTAssertTrue(food.baseUnit == "g" || food.baseUnit == "ml")
        }
    }

    func test_search_finds_banane_by_exact_and_plural_and_substring() {
        XCTAssertTrue(GenericFoodCatalog.shared.search("Banane").contains { $0.name == "Banane" })
        XCTAssertTrue(GenericFoodCatalog.shared.search("Bananen").contains { $0.name == "Banane" })
        XCTAssertTrue(GenericFoodCatalog.shared.search("bana").contains { $0.name == "Banane" })
    }

    func test_search_empty_query_returns_nothing() {
        XCTAssertTrue(GenericFoodCatalog.shared.search("   ").isEmpty)
    }
}
```

- [ ] **Step 4: Run test to verify it fails**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/GenericFoodCatalogTests`
Expected: FAIL — `GenericFoodCatalog` undefined.

- [ ] **Step 5: Implement the loader**

`GabrielFuel/GabrielFuel/Services/GenericFoodCatalog.swift`:
```swift
import Foundation

/// Loads the bundled generic-food catalog into memory once and answers
/// synchronous prefix/substring searches. Read-only; never mutated at runtime.
final class GenericFoodCatalog {
    static let shared = GenericFoodCatalog()

    let all: [GenericFood]
    /// Parallel array of normalized match material, index-aligned with `all`.
    private let keys: [(matchKey: String, normalizedName: String, tokens: [String])]

    init(bundle: Bundle = .main) {
        let loaded = Self.load(from: bundle)
        all = loaded
        keys = loaded.map { food in
            (FoodTextNormalizer.matchKey(food.name),
             FoodTextNormalizer.normalize(food.name),
             FoodTextNormalizer.tokens(food.name))
        }
    }

    private static func load(from bundle: Bundle) -> [GenericFood] {
        guard let url = bundle.url(forResource: "GenericFoods", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let foods = try? JSONDecoder().decode([GenericFood].self, from: data) else {
            // Degrade gracefully: missing/corrupt bundle resource must not crash the app.
            assertionFailure("GenericFoods.json missing or undecodable")
            return []
        }
        return foods
    }

    /// Case/umlaut-insensitive search. Matches prefix, token, or substring on the
    /// normalized name (final ordering is decided later by FoodSearchRanker).
    func search(_ query: String, limit: Int = 25) -> [GenericFood] {
        let nq = FoodTextNormalizer.normalize(query)
        guard !nq.isEmpty else { return [] }
        let kq = FoodTextNormalizer.matchKey(query)
        var hits: [GenericFood] = []
        for (i, k) in keys.enumerated() {
            if k.normalizedName.contains(nq) || k.matchKey == kq || k.tokens.contains(where: { $0.hasPrefix(nq) }) {
                hits.append(all[i])
                if hits.count >= limit { break }
            }
        }
        return hits
    }
}
```

- [ ] **Step 6: Run test to verify it passes**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/GenericFoodCatalogTests`
Expected: PASS. If it fails to find the JSON, confirm `GenericFoods.json` is in "Copy Bundle Resources" for the test host (it loads from `.main`, which under XCTest is the app bundle).

- [ ] **Step 7: Commit**

```bash
git add GabrielFuel/GabrielFuel/Models/GenericFood.swift \
        GabrielFuel/GabrielFuel/Services/GenericFoodCatalog.swift \
        GabrielFuel/GabrielFuel/Resources/GenericFoods.json \
        GabrielFuelTests/GenericFoodCatalogTests.swift
git commit -m "feat(search): bundled generic-food catalog (bootstrap core) + in-memory search"
```

---

## Task 3: Offline build pipeline (`build_generic_foods.py`)

Produces the full ~1,500-row `GenericFoods.json` from the BLS 4.0 spreadsheet. Runnable without the spreadsheet via `--self-test` (validates schema on the committed core). The raw BLS file is **not** committed.

**Files:**
- Create: `scripts/build_generic_foods.py`
- Create: `scripts/generic_foods_core.csv` (the 7 bootstrap rows above, as the human-editable source of the core)

- [ ] **Step 1: Write the core CSV**

`scripts/generic_foods_core.csv` (header + the 7 bootstrap foods; columns match `GenericFood`):
```csv
id,name,kcal,protein,carbs,fat,sugar,fiber,salt,baseUnit,category,defaultServingName,defaultServingGrams
core-banane,Banane,89,1.1,20.0,0.3,12.2,2.6,0.0,g,fruit,Stück,120
core-apfel,Apfel,52,0.3,14.0,0.2,10.4,2.4,0.0,g,fruit,Stück,150
core-ei,Ei,155,13.0,1.1,11.0,1.1,0.0,0.3,g,egg,Stück,58
core-reis-gekocht,Reis, gekocht,130,2.7,28.0,0.3,0.1,0.4,0.0,g,grain,Portion,150
core-magerquark,Magerquark,67,12.0,4.0,0.2,4.0,0.0,0.1,g,dairy,Becher,250
core-haferflocken,Haferflocken,372,13.5,58.7,7.0,0.7,10.0,0.0,g,grain,Portion,50
core-haehnchenbrust,Hähnchenbrust,108,23.0,0.0,1.8,0.0,0.0,0.1,g,meat,Portion,150
```
> "Reis, gekocht" contains a comma — when editing this CSV, quote that field: `"Reis, gekocht"`. The script uses Python's `csv` module which handles quoting.

- [ ] **Step 2: Write the build script**

`scripts/build_generic_foods.py`:
```python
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
        kcal = r[col("GCAL")]  # kcal/100g column in BLS
        if kcal in (None, ""):
            continue
        foods.append({
            "id": sbls, "name": str(r[col("ST")]).strip(),  # ST = food name (German)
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
```
> BLS column codes (`SBLS`, `ST`, `GCAL`, `ZE`, `ZK`, `ZF`, `ZZ`, `ZB`) follow the BLS 4.0 field-key convention; verify against the actual workbook header on first run and adjust `col(...)` names if the release differs.

- [ ] **Step 3: Run the self-test (regenerates JSON from core, validates)**

Run (from repo root): `python3 scripts/build_generic_foods.py --self-test`
Expected: `Wrote 7 foods -> .../GenericFoods.json` and no validation errors.

- [ ] **Step 4: Confirm the regenerated JSON still passes the Task 2 tests**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/GenericFoodCatalogTests`
Expected: PASS (script output must be equivalent to the hand-written JSON).

- [ ] **Step 5: Document the BLS download in the README build section**

Add to `README.md` near the build section: a short "Generic-food catalog" note — where to download BLS 4.0 (CC BY 4.0, Max-Rubner-Institut, blsdb.de), that it's not committed, and the full-build command from Step 2's docstring. Add MRI attribution requirement.

- [ ] **Step 6: Commit**

```bash
git add scripts/build_generic_foods.py scripts/generic_foods_core.csv \
        GabrielFuel/GabrielFuel/Resources/GenericFoods.json README.md
git commit -m "build(catalog): reproducible BLS->GenericFoods.json pipeline + core CSV"
```

---

## Task 4: Reranker (`FoodSearchRanker`)

Pure scoring. The golden-query test is the behavioral lock for "generic wins".

**Files:**
- Create: `GabrielFuel/GabrielFuel/Services/FoodSearchRanker.swift`
- Test: `GabrielFuelTests/FoodSearchRankerTests.swift`

- [ ] **Step 1: Write the failing test**

`GabrielFuelTests/FoodSearchRankerTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class FoodSearchRankerTests: XCTestCase {
    private func cand(_ name: String, _ source: RankableCandidate.Source,
                      nova: Int? = nil, generic: Bool = false,
                      scans: Int? = nil, completeness: Double? = nil,
                      favorite: Bool = false) -> RankableCandidate {
        RankableCandidate(name: name, source: source, isFavorite: favorite,
                          isRecent: false, novaGroup: nova, isGenericCategory: generic,
                          uniqueScansN: scans, completeness: completeness)
    }

    /// The generic staple must outscore every branded/processed decoy for each query.
    func test_generic_staple_wins_golden_queries() {
        let cases: [(String, RankableCandidate, [RankableCandidate])] = [
            ("Banane", cand("Banane", .generic, nova: 1, generic: true),
             [cand("Chiquita Banane", .off, nova: 1, scans: 800),
              cand("Bananenchips", .off, nova: 4, scans: 1200),
              cand("Bananenbrot", .off, nova: 3, scans: 200)]),
            ("Apfel", cand("Apfel", .generic, nova: 1, generic: true),
             [cand("Apfelmus", .off, nova: 3, scans: 500),
              cand("Apfelsaft", .off, nova: 4, scans: 900)]),
            ("Ei", cand("Ei", .generic, nova: 1, generic: true),
             [cand("Eiscreme", .off, nova: 4, scans: 600),
              cand("Eier Ravioli", .off, nova: 4, scans: 300)]),
            ("Haferflocken", cand("Haferflocken", .generic, nova: 1, generic: true),
             [cand("Haferflocken Schoko Riegel", .off, nova: 4, scans: 1500)]),
        ]
        for (query, winner, decoys) in cases {
            let ws = FoodSearchRanker.score(query: query, candidate: winner)
            for d in decoys {
                XCTAssertGreaterThan(ws, FoodSearchRanker.score(query: query, candidate: d),
                    "‘\(winner.name)’ should beat ‘\(d.name)’ for query ‘\(query)’")
            }
        }
    }

    func test_favorite_local_outranks_unrelated_brand() {
        let fav = cand("Magerquark", .local, generic: false, favorite: true)
        let brand = cand("Quark Dessert Vanille", .off, nova: 4, scans: 2000)
        XCTAssertGreaterThan(FoodSearchRanker.score(query: "Magerquark", candidate: fav),
                             FoodSearchRanker.score(query: "Magerquark", candidate: brand))
    }

    func test_rank_sorts_descending_and_is_stable_for_ties() {
        let items = [cand("Banane", .off), cand("Banane", .generic, nova: 1, generic: true)]
        let ranked = FoodSearchRanker.rank(query: "Banane", items: items, name: { $0.name }, candidate: { $0 })
        XCTAssertEqual(ranked.first?.source, .generic)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/FoodSearchRankerTests`
Expected: FAIL — `RankableCandidate` / `FoodSearchRanker` undefined.

- [ ] **Step 3: Implement**

`GabrielFuel/GabrielFuel/Services/FoodSearchRanker.swift`:
```swift
import Foundation

/// Source-tagged projection of a search candidate, carrying every signal the
/// ranker uses. Built from GenericFood / FoodItem / OFFProduct in the ViewModel.
struct RankableCandidate {
    enum Source { case generic, local, off }
    let name: String
    let source: Source
    let isFavorite: Bool
    let isRecent: Bool
    let novaGroup: Int?
    let isGenericCategory: Bool   // fruit/veg/etc.
    let uniqueScansN: Int?
    let completeness: Double?
}

/// Pure relevance scorer. All weights live here so tuning is one place and the
/// golden-query test locks "generic staple wins" against regressions.
enum FoodSearchRanker {
    static func score(query: String, candidate c: RankableCandidate) -> Double {
        let q = FoodTextNormalizer.normalize(query)
        let n = FoodTextNormalizer.normalize(c.name)
        guard !q.isEmpty, !n.isEmpty else { return 0 }

        let qTokens = FoodTextNormalizer.tokens(query)
        let nTokens = FoodTextNormalizer.tokens(c.name)
        let qLen = Double(q.count), nLen = Double(max(n.count, 1))

        // 1. Name match tier.
        var base: Double
        if n == q || FoodTextNormalizer.matchKey(c.name) == FoodTextNormalizer.matchKey(query) {
            base = 1000
        } else if n.hasPrefix(q) {
            base = 600 + 100 * (qLen / nLen)
        } else if nTokens.contains(q) {
            base = 450
        } else if n.contains(q) {
            base = 300
        } else {
            base = 200 * jaccard(Set(qTokens), Set(nTokens))
        }

        // 2. Tightness: reward short names close to the query length.
        base += 80 * (qLen / nLen)
        // 3. Extra-token penalty: sinks "Bananen chips", "Apfel mus", etc.
        base -= 35 * Double(max(0, nTokens.count - qTokens.count))

        // 4. Source boosts.
        switch c.source {
        case .generic: base += 120
        case .local:   base += 50
        case .off:     break
        }
        if c.isFavorite { base += 180 }
        if c.isRecent   { base += 40 }

        // 5. Genericness vs processed.
        if c.novaGroup == 1 { base += 60 }
        if c.isGenericCategory { base += 40 }
        if let nova = c.novaGroup, nova >= 4 { base -= 60 }

        // 6. Popularity tiebreaker (log-damped).
        if let scans = c.uniqueScansN, scans > 0 {
            base += min(50, 15 * log10(1 + Double(scans)))
        }
        // 7. Down-rank near-empty OFF entries.
        if let comp = c.completeness, comp < 0.3 { base -= 40 }

        return base
    }

    /// Sort items by descending score; stable for equal scores (preserves input order).
    static func rank<T>(query: String, items: [T],
                        name: (T) -> String, candidate: (T) -> RankableCandidate) -> [T] {
        items.enumerated()
            .map { (idx, item) in (idx, item, score(query: query, candidate: candidate(item))) }
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }
            .map { $0.1 }
    }

    private static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty || !b.isEmpty else { return 0 }
        let inter = Double(a.intersection(b).count)
        let union = Double(a.union(b).count)
        return union == 0 ? 0 : inter / union
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/FoodSearchRankerTests`
Expected: PASS. If any golden case fails, the weights in `score` are the single tuning point — adjust constants until the generic staple wins, then re-run.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/FoodSearchRanker.swift GabrielFuelTests/FoodSearchRankerTests.swift
git commit -m "feat(search): pure reranker with golden-query lock (generic staple wins)"
```

---

## Task 5: Data-model changes (`FoodSource.generic`, `FoodItem.catalogId`)

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Models/FoodItem.swift`
- Modify: `GabrielFuelTests/AuditRegressionTests.swift:497-498,584`

- [ ] **Step 1: Update the stability test FIRST (it should fail)**

In `GabrielFuelTests/AuditRegressionTests.swift`, update the locked set assertion and the fixture:
```swift
// in test_FoodSource_rawValues_locked():
XCTAssertEqual(FoodSource.manual.rawValue, "manual")
XCTAssertEqual(FoodSource.openFoodFacts.rawValue, "openfoodfacts")
XCTAssertEqual(FoodSource.generic.rawValue, "generic")
XCTAssertEqual(Set(FoodSource.allCasesForStability.map(\.rawValue)),
               ["manual", "openfoodfacts", "generic"],
               "FoodSource gained or lost a case — update locked set + add a migration stage")
```
```swift
// the extension near line 584:
static var allCasesForStability: [FoodSource] { [.manual, .openFoodFacts, .generic] }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/AuditRegressionTests/test_FoodSource_rawValues_locked`
Expected: FAIL — `FoodSource.generic` undefined.

- [ ] **Step 3: Add the case + the field**

In `GabrielFuel/GabrielFuel/Models/FoodItem.swift`, extend the enum:
```swift
enum FoodSource: String, Codable {
    case manual = "manual"
    case openFoodFacts = "openfoodfacts"
    /// Bundled BLS generic-food catalog. Additive — no existing row decodes to it.
    case generic = "generic"
}
```
Add the stored property (next to `openFoodFactsId`):
```swift
    /// Bundled-catalog id (BLS SBLS code) for dedup on re-log. Optional → lightweight-migration safe.
    var catalogId: String?
```
Add it to the initializer parameter list (after `openFoodFactsId: String? = nil`):
```swift
        openFoodFactsId: String? = nil,
        catalogId: String? = nil,
        imageURL: String? = nil,
```
and assign in the body (after `self.openFoodFactsId = openFoodFactsId`):
```swift
        self.catalogId = catalogId
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/AuditRegressionTests`
Expected: PASS. (SwiftData lightweight migration: adding an optional property + a new enum case is non-breaking; existing stores load unchanged.)

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Models/FoodItem.swift GabrielFuelTests/AuditRegressionTests.swift
git commit -m "feat(model): FoodSource.generic + FoodItem.catalogId for catalog dedup"
```

---

## Task 6: Search-a-licious endpoint + ranking signals + User-Agent + throttle

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/OpenFoodFactsService.swift`
- Test: `GabrielFuelTests/OFFSearchParsingTests.swift`

- [ ] **Step 1: Write the failing parser tests**

`GabrielFuelTests/OFFSearchParsingTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class OFFSearchParsingTests: XCTestCase {
    /// Search-a-licious returns hits[] with the ranking signals we now read.
    func test_parses_search_a_licious_hit_with_signals() {
        let dict: [String: Any] = [
            "product_name": "Chiquita Banane",
            "code": "1234567890123",
            "nutriments": ["energy-kcal_100g": 89.0, "proteins_100g": 1.1, "carbohydrates_100g": 20.0, "fat_100g": 0.3],
            "categories_tags": ["en:fruits", "en:bananas"],
            "nova_groups_tags": ["1"],
            "unique_scans_n": 812,
            "completeness": 0.85,
            "serving_size": "118g",
            "image_front_small_url": "https://x/y.jpg",
            "_id": "1234567890123"
        ]
        let p = OpenFoodFactsService.parseProduct(dict)
        XCTAssertEqual(p?.name, "Chiquita Banane")
        XCTAssertEqual(p?.caloriesPer100g, 89.0)
        XCTAssertEqual(p?.categoriesTags, ["en:fruits", "en:bananas"])
        XCTAssertEqual(p?.novaGroup, 1)
        XCTAssertEqual(p?.uniqueScansN, 812)
        XCTAssertEqual(p?.completeness ?? 0, 0.85, accuracy: 0.001)
    }

    /// Legacy products[] entries (no signals) still parse — fields default to nil.
    func test_parses_legacy_product_without_signals() {
        let dict: [String: Any] = [
            "product_name": "Banane",
            "nutriments": ["energy-kcal_100g": 89.0]
        ]
        let p = OpenFoodFactsService.parseProduct(dict)
        XCTAssertEqual(p?.name, "Banane")
        XCTAssertNil(p?.uniqueScansN)
        XCTAssertEqual(p?.categoriesTags, [])
    }

    func test_user_agent_uses_required_format() {
        // Contact-form User-Agent: "AppName/Version (contact)".
        XCTAssertTrue(OpenFoodFactsService.userAgentValue.contains("/"))
        XCTAssertTrue(OpenFoodFactsService.userAgentValue.contains("("))
        XCTAssertTrue(OpenFoodFactsService.userAgentValue.contains("@"))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/OFFSearchParsingTests`
Expected: FAIL — `categoriesTags`/`novaGroup`/`uniqueScansN`/`completeness`/`userAgentValue` undefined.

- [ ] **Step 3: Extend `OFFProduct` with ranking signals**

In `OpenFoodFactsService.swift`, add to `struct OFFProduct`:
```swift
    /// Ranking signals (Search-a-licious). Empty/nil for legacy results.
    var categoriesTags: [String] = []
    var novaGroup: Int? = nil
    var uniqueScansN: Int? = nil
    var completeness: Double? = nil
```

- [ ] **Step 4: Make the User-Agent compliant + testable**

Replace the private `userAgent` constant with an internal static so the test can read it:
```swift
    /// OFF requires "AppName/Version (contact)". The old "GabrielFuel iOS App"
    /// violated the format and risked an IP ban.
    static let userAgentValue = "GabrielFuel/1.0 (gfelb@hotmail.com)"
```
Replace the two `request.setValue(userAgent, forHTTPHeaderField: "User-Agent")` sites with `Self.userAgentValue`.

- [ ] **Step 5: Parse the signals in `parseProduct`**

In `parseProduct`, before the `return OFFProduct(...)`, add:
```swift
        let categories = dict["categories_tags"] as? [String] ?? []
        // nova: prefer nova_groups_tags ["1"], fall back to nova_group number.
        let nova: Int? = {
            if let tags = dict["nova_groups_tags"] as? [String], let first = tags.first { return Int(first) }
            return doubleValue(dict["nova_group"]).map { Int($0) }
        }()
        let scans = doubleValue(dict["unique_scans_n"]).map { Int($0) }
        let completeness = doubleValue(dict["completeness"])
```
and add the new fields to the `OFFProduct(...)` initializer call:
```swift
            offId: dict["_id"] as? String,
            categoriesTags: categories,
            novaGroup: nova,
            uniqueScansN: scans,
            completeness: completeness
```
> Confirm the memberwise-init argument order matches the struct field order, or use labeled args (Swift requires order match for memberwise init — keep the new fields last in both the struct and the call).

- [ ] **Step 6: Run tests to verify they pass**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/OFFSearchParsingTests`
Expected: PASS.

- [ ] **Step 7: Switch `search` to Search-a-licious with a legacy fallback**

Replace the body of `func search(query:)` so it calls a new primary path and falls back. Add:
```swift
    func search(query: String) async throws -> [OFFProduct] {
        do {
            return try await searchALicious(query: query)
        } catch {
            // Search-a-licious has no SLA — fall back to the legacy endpoint so
            // search never hard-fails when the new host is degraded.
            return try await searchLegacy(query: query)
        }
    }

    private func searchALicious(query: String) async throws -> [OFFProduct] {
        try await throttle()
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let fields = "product_name,code,nutriments,serving_size,image_front_small_url,categories_tags,nova_groups_tags,unique_scans_n,completeness"
        let urlString = "https://search.openfoodfacts.org/search?q=\(encoded)&langs=de&countries_tags=en:germany&sort_by=-popularity_key&page_size=20&fields=\(fields)"
        guard let url = URL(string: urlString) else { throw OFFError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue(Self.userAgentValue, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OFFError.invalidResponse }
        guard http.statusCode == 200 else { throw Self.error(forStatus: http.statusCode) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = json["hits"] as? [[String: Any]] else { throw OFFError.invalidResponse }
        return hits.compactMap { Self.parseProduct($0) }
    }
```
Rename the existing legacy implementation to `private func searchLegacy(query:)` (the current `cgi/search.pl` body, unchanged except the method name and using `Self.userAgentValue`).

- [ ] **Step 8: Relax the throttle**

Change `minRequestInterval` from `3.0` to `1.0` (a light safety floor; the ViewModel's 350 ms debounce + cancel-in-flight is the real limiter, keeping a single user under OFF's 10 req/min-per-IP). Update the comment on the constant accordingly.

- [ ] **Step 9: Run the full suite**

Run: `xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17'`
Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 10: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/OpenFoodFactsService.swift GabrielFuelTests/OFFSearchParsingTests.swift
git commit -m "feat(off): Search-a-licious endpoint + ranking signals, compliant UA, relaxed throttle"
```

---

## Task 7: Merged local-first search in the ViewModel

**Files:**
- Create: `GabrielFuel/GabrielFuel/Models/SearchResult.swift`
- Modify: `GabrielFuel/GabrielFuel/ViewModels/FoodDatabaseViewModel.swift`
- Test: extend `GabrielFuelTests/FoodSearchRankerTests.swift` (merge/dedup live as static helpers for testability)

- [ ] **Step 1: Define the unified result type**

`GabrielFuel/GabrielFuel/Models/SearchResult.swift`:
```swift
import Foundation

/// One row in the seamless merged results list. The UI renders all cases
/// identically (no source badge); the case only drives selection routing + icon.
enum SearchResult: Identifiable, Equatable {
    case generic(GenericFood)
    case local(FoodItem)
    case off(OFFProduct)

    var id: String {
        switch self {
        case .generic(let g): return "g:\(g.id)"
        case .local(let f):   return "l:\(f.id.uuidString)"
        case .off(let p):     return "o:\(p.offId ?? p.barcode ?? p.name)"
        }
    }

    var displayName: String {
        switch self {
        case .generic(let g): return g.name
        case .local(let f):   return f.name
        case .off(let p):     return p.name
        }
    }

    static func == (a: SearchResult, b: SearchResult) -> Bool { a.id == b.id }
}
```

- [ ] **Step 2: Add the merge/dedup/rank helper as a testable static, write its test**

Add to `FoodSearchRankerTests.swift`:
```swift
extension FoodSearchRankerTests {
    func test_merge_dedups_catalog_over_off_by_name() {
        let g = GenericFood(id: "core-banane", name: "Banane", kcal: 89, protein: 1.1, carbs: 20, fat: 0.3,
                            sugar: 12, fiber: 2.6, salt: 0, baseUnit: "g", category: "fruit",
                            defaultServingName: "Stück", defaultServingGrams: 120)
        let offDup = OFFProduct(name: "Banane", caloriesPer100g: 90, proteinPer100g: nil, carbsPer100g: nil,
                                fatPer100g: nil, servingSize: nil, imageURL: nil, barcode: nil, offId: "x")
        let offDistinct = OFFProduct(name: "Bananenchips", caloriesPer100g: 519, proteinPer100g: nil, carbsPer100g: nil,
                                     fatPer100g: nil, servingSize: nil, imageURL: nil, barcode: nil, offId: "y")
        let merged = FoodDatabaseViewModel.mergeRankDedup(
            query: "Banane", generic: [g], local: [], off: [offDup, offDistinct])
        // The OFF "Banane" duplicate collapses into the catalog one; chips remains.
        XCTAssertEqual(merged.filter { $0.displayName == "Banane" }.count, 1)
        XCTAssertEqual(merged.first, .generic(g))
        XCTAssertTrue(merged.contains(.off(offDistinct)))
    }
}
```
> If `OFFProduct`'s memberwise init signature differs, match it exactly here.

- [ ] **Step 3: Run test to verify it fails**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/FoodSearchRankerTests/test_merge_dedups_catalog_over_off_by_name`
Expected: FAIL — `mergeRankDedup` undefined.

- [ ] **Step 4: Implement merge/dedup/rank + candidate projection in the ViewModel**

In `FoodDatabaseViewModel.swift` add the catalog dependency and helpers:
```swift
    private let catalog = GenericFoodCatalog.shared
    var results: [SearchResult] = []   // replaces direct use of offResults in the UI

    /// Builds a RankableCandidate for any result (favorites/recents from the local set).
    static func candidate(for result: SearchResult, favoriteIds: Set<UUID>) -> RankableCandidate {
        switch result {
        case .generic(let g):
            return RankableCandidate(name: g.name, source: .generic, isFavorite: false, isRecent: false,
                                     novaGroup: g.novaGroup, isGenericCategory: g.category != nil,
                                     uniqueScansN: nil, completeness: nil)
        case .local(let f):
            return RankableCandidate(name: f.name, source: .local, isFavorite: f.isFavorite, isRecent: false,
                                     novaGroup: nil, isGenericCategory: false,
                                     uniqueScansN: nil, completeness: nil)
        case .off(let p):
            let generic = p.categoriesTags.contains { $0 == "en:fruits" || $0 == "en:vegetables" }
            return RankableCandidate(name: p.name, source: .off, isFavorite: false, isRecent: false,
                                     novaGroup: p.novaGroup, isGenericCategory: generic,
                                     uniqueScansN: p.uniqueScansN, completeness: p.completeness)
        }
    }

    /// Merge the three sources, drop cross-source duplicates (prefer generic > local > off),
    /// then rank. Pure & static for testability.
    static func mergeRankDedup(query: String, generic: [GenericFood],
                               local: [FoodItem], off: [OFFProduct]) -> [SearchResult] {
        var byKey: [String: SearchResult] = [:]
        func key(_ name: String) -> String { FoodTextNormalizer.matchKey(name) }
        // Priority order of insertion: generic first, then local, then off (first wins).
        for g in generic { byKey[key(g.name)] = byKey[key(g.name)] ?? .generic(g) }
        for f in local   { byKey[key(f.name)] = byKey[key(f.name)] ?? .local(f) }
        for p in off     { byKey[key(p.name)] = byKey[key(p.name)] ?? .off(p) }
        let deduped = Array(byKey.values)
        let favIds: Set<UUID> = Set(local.filter(\.isFavorite).map(\.id))
        return FoodSearchRanker.rank(query: query, items: deduped,
                                     name: { $0.displayName },
                                     candidate: { candidate(for: $0, favoriteIds: favIds) })
    }
```
> Dedup uses the singular match-key, so "Banane" (catalog) and "Banane" (OFF) collapse while "Bananenchips" stays distinct. Same-key entries keep the higher-priority source.

- [ ] **Step 5: Rewire `triggerOFFSearch` into a local-first merged search**

Replace the local `search(localItems:)` usage path. Add a synchronous recompute and make the OFF task merge into `results`:
```swift
    /// Synchronous local-first results (catalog + local SwiftData). Call on every keystroke.
    func recomputeLocalFirst(localItems: [FoodItem]) {
        guard !searchText.isEmpty else { results = []; return }
        let generic = catalog.search(searchText)
        let local = localItems.filter { FoodTextNormalizer.normalize($0.name).contains(FoodTextNormalizer.normalize(searchText)) }
        results = Self.mergeRankDedup(query: searchText, generic: generic, local: local, off: [])
    }

    /// Debounced remote search that re-merges OFF results into the list.
    func triggerOFFSearch(isConnected: Bool, localItems: [FoodItem]) {
        searchTask?.cancel()
        recomputeLocalFirst(localItems: localItems)   // instant, offline-safe
        guard !searchText.isEmpty, isConnected else { return }
        let query = searchText
        let generic = catalog.search(query)
        let local = localItems.filter { FoodTextNormalizer.normalize($0.name).contains(FoodTextNormalizer.normalize(query)) }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { isSearchingOFF = true; offError = nil }
            do {
                let off = try await offService.search(query: query)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.searchText == query else { return }
                    self.results = Self.mergeRankDedup(query: query, generic: generic, local: local, off: off)
                    self.isSearchingOFF = false
                }
            } catch {
                if Task.isCancelled { return }
                let message = { () -> String in
                    if case OFFError.rateLimited = error { return "Zu viele Anfragen – gleich nochmal versuchen" }
                    return "OpenFoodFacts nicht erreichbar"
                }()
                await MainActor.run {
                    guard self.searchText == query else { return }
                    self.offError = message
                    self.isSearchingOFF = false
                }
            }
        }
    }
```
Keep `offResults`/`isSearchingOFF`/`offError` declarations; `offResults` is now unused by the UI and may be deleted once Task 8 compiles.

- [ ] **Step 6: Add `createFoodItem(from: GenericFood)`**

```swift
    /// Materializes a catalog food into a persisted FoodItem (or returns the existing one).
    /// Mirrors createFoodItem(from: OFFProduct). Generic foods enter the store only on log.
    func createFoodItem(from food: GenericFood, context: ModelContext) -> FoodItem {
        if !food.id.isEmpty {
            let id = food.id
            var d = FetchDescriptor<FoodItem>(predicate: #Predicate { $0.catalogId == id })
            d.fetchLimit = 1
            if let hit = (try? context.fetch(d))?.first { return hit }
        }
        var options = [ServingOption(name: food.baseUnit, gramEquivalent: 1)]
        var defaultIndex = 0
        if let name = food.defaultServingName, let g = food.defaultServingGrams, g > 0 {
            options.append(ServingOption(name: name, gramEquivalent: g))
            defaultIndex = 1
        }
        let item = FoodItem(
            name: food.name, caloriesPer100: food.kcal, baseUnit: food.baseUnit,
            proteinPer100: food.protein, carbsPer100: food.carbs, fatPer100: food.fat,
            sugarPer100: food.sugar, fiberPer100: food.fiber, saltPer100: food.salt,
            servingOptions: options, defaultServingIndex: defaultIndex,
            catalogId: food.id, source: .generic
        )
        context.insert(item)
        return item
    }
```
> Confirm the `FoodItem.init` argument order; `catalogId` and `source` are the last two params per Task 5.

- [ ] **Step 7: Run tests**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/FoodSearchRankerTests`
Expected: PASS (incl. the merge/dedup test).

- [ ] **Step 8: Commit**

```bash
git add GabrielFuel/GabrielFuel/Models/SearchResult.swift \
        GabrielFuel/GabrielFuel/ViewModels/FoodDatabaseViewModel.swift \
        GabrielFuelTests/FoodSearchRankerTests.swift
git commit -m "feat(search): local-first merged search with dedup + catalog->FoodItem import"
```

---

## Task 8: Seamless merged results UI (`AddFoodSheet`)

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Home/AddFoodSheet.swift` (`SearchFoodView` body ~289-378, add `SearchResultRow`, extend `AddFoodSheet` selection handlers ~118-160)

- [ ] **Step 1: Add a category-icon helper + the unified row**

Append to `AddFoodSheet.swift`:
```swift
/// Maps a food to a uniform leading emoji so catalog and OFF rows look identical
/// (no product photos — a photo-vs-icon split would reveal the source).
enum FoodIcon {
    static func emoji(category: String?, name: String) -> String {
        switch category {
        case "fruit": return "🍓"
        case "vegetable": return "🥦"
        case "grain": return "🌾"
        case "dairy": return "🥛"
        case "meat": return "🍗"
        case "fish": return "🐟"
        case "egg": return "🥚"
        case "nuts": return "🥜"
        case "drink": return "🥤"
        default: return "🍽️"
        }
    }
}

/// One seamless result row — identical styling for every source. ★ only for favorites.
struct SearchResultRow: View {
    let result: SearchResult
    let onTap: () -> Void

    private var icon: String {
        switch result {
        case .generic(let g): return FoodIcon.emoji(category: g.category, name: g.name)
        case .local(let f):   return FoodIcon.emoji(category: nil, name: f.name)
        case .off:            return "🍽️"
        }
    }
    private var kcalPer100: Int {
        switch result {
        case .generic(let g): return Int(g.kcal)
        case .local(let f):   return Int(f.caloriesPer100)
        case .off(let p):     return Int(p.caloriesPer100g)
        }
    }
    private var isFavorite: Bool { if case .local(let f) = result { return f.isFavorite }; return false }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Text(icon).font(.system(size: 20))
                    .frame(width: 34, height: 34)
                    .background(Color.themeBorder.opacity(0.4), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.displayName).font(.appBody)
                    Text("\(kcalPer100.formatted()) kcal / 100").font(.appCaption).foregroundStyle(Color.textSecondary)
                }
                Spacer()
                if isFavorite { Image(systemName: "star.fill").foregroundStyle(Color.seaGlass).font(.appCaption) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.textPrimary)
    }
}
```

- [ ] **Step 2: Replace the "Lokal" + "OpenFoodFacts" sections with one merged list**

In `SearchFoodView.body`, replace the `else { ... }` branch (the `localResults` + `OpenFoodFacts` sections, ~327-363) with:
```swift
                } else {
                    Section("Treffer") {
                        ForEach(viewModel.results) { result in
                            SearchResultRow(result: result) { onSelectResult(result) }
                        }
                        if viewModel.isSearchingOFF {
                            OFFSkeletonRow()   // appended BELOW existing local-first rows
                        } else if viewModel.results.isEmpty, let err = viewModel.offError {
                            Text(err).foregroundStyle(Color.warningRed).font(.appCaption)
                        }
                    }
                }
```
Add a single new closure to `SearchFoodView`'s properties (replacing `onSelectFoodItem`/`onSelectOFFProduct` usage in the search list — keep those for the "Zuletzt"/"Favoriten" sections which still use `FoodItemRow`):
```swift
    let onSelectResult: (SearchResult) -> Void
```

- [ ] **Step 3: Drive the search + render path off `results`**

In `SearchFoodView`, update the `.onChange(of:)`/trigger to call the new signature. Find where `viewModel.triggerOFFSearch(isConnected:)` is called (the `onChange` of `searchText` and the network `onChange`) and change to pass `localItems: allFoodItems`:
```swift
            .onChange(of: viewModel.searchText) {
                viewModel.triggerOFFSearch(isConnected: isConnected, localItems: allFoodItems)
            }
```
(Apply the same `localItems:` argument at the `AddFoodSheet` network `onChange` site ~245-246.)

- [ ] **Step 4: Handle merged selection in `AddFoodSheet`**

In `AddFoodSheet.body` where `SearchFoodView` is constructed (~134-160), replace the separate `onSelectFoodItem`/`onSelectOFFProduct` wiring for the search list with one `onSelectResult` that routes by case:
```swift
                    onSelectResult: { result in
                        switch result {
                        case .generic(let food):
                            let item = viewModel.createFoodItem(from: food, context: modelContext)
                            selectedFoodItem = item
                            showPortionPicker = true
                        case .local(let item):
                            selectedFoodItem = item
                            showPortionPicker = true
                        case .off(let product):
                            selectedProduct = product   // existing OFFPortionPickerView path
                        }
                    },
```
> Keep the existing `onSelectFoodItem` closure if "Zuletzt verwendet"/"Favoriten" rows still call it; otherwise fold those into `onSelectResult(.local(item))`. Match the existing portion-picker presentation state names (`selectedFoodItem`, `showPortionPicker`, `selectedProduct`) exactly as they appear in the file.

- [ ] **Step 5: Build for the simulator (UI has no unit test — compile + smoke)**

Run (from `GabrielFuel/`):
```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel \
  -destination 'platform=iOS Simulator,name=iPhone 17' build 2>&1 | tail -15
```
Expected: `** BUILD SUCCEEDED **`. Fix any signature mismatches (closure names, init order) until it compiles.

- [ ] **Step 6: Manual smoke test**

Launch in the simulator (Xcode ⌘R or `xcrun simctl`). In a meal's "Lebensmittel hinzufügen" → Suche, type "Banane". Confirm:
- "Banane" (catalog) appears **instantly** at the top before any network, and survives airplane mode.
- With network on, branded results stream in below; "Banane" stays #1, "Bananenchips" is lower.
- No "BASIS/MARKE" badges; rows look uniform; tapping "Banane" opens the portion picker and logs correctly.

- [ ] **Step 7: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Home/AddFoodSheet.swift
git commit -m "feat(search): seamless merged results list (no source badges, uniform icons)"
```

---

## Task 9: Data-source attribution in Settings

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift`

- [ ] **Step 1: Add a quiet attribution section**

Near the bottom of the settings `List`/`Form` (after the "Export" section ~167, before/after the destructive "Alle Daten löschen" section ~194), add:
```swift
                Section("Datenquellen") {
                    Text("Nährwertdaten: Bundeslebensmittelschlüssel (BLS) 4.0 © Max-Rubner-Institut (CC BY 4.0) · OpenFoodFacts (ODbL)")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
```
> Match the surrounding section style (`Section("…") { … }`) exactly as used elsewhere in the file.

- [ ] **Step 2: Build to confirm it compiles**

Run: `xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift
git commit -m "chore(legal): BLS + OpenFoodFacts data-source attribution in Settings"
```

---

## Task 10: Full verification

**Files:** none.

- [ ] **Step 1: Run the entire test suite**

Run (from `GabrielFuel/`):
```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel \
  -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -25
```
Expected: `** TEST SUCCEEDED **`. All prior tests + the new normalizer/catalog/ranker/parsing/stability tests green.

- [ ] **Step 2: Confirm the golden-query lock specifically**

Run: `xcodebuild test ... -only-testing:GabrielFuelTests/FoodSearchRankerTests/test_generic_staple_wins_golden_queries`
Expected: PASS.

- [ ] **Step 3: Offline smoke**

In the simulator, enable airplane mode, search "apfel"/"ei"/"reis". Confirm catalog results appear with no error banner blocking them.

- [ ] **Step 4: Final commit (if any cleanup)**

```bash
git add -A && git commit -m "test: full-suite verification for generic-catalog search" || echo "nothing to commit"
```

---

## Self-Review Notes (author)

- **Spec coverage:** catalog (T2,T3) · Search-a-licious + signals + UA + throttle (T6) · ranker + golden test (T4) · local-first merge + dedup (T7) · seamless UI (T8) · model `.generic`/`catalogId` (T5) · attribution (T9). All spec sections mapped.
- **Known approximation:** the committed catalog ships with a 7-row bootstrap; the ~1,500 target is reached by running Task 3 against the downloaded BLS file (documented human step, not a code blocker). Flagged in T2/T3 and surfaced at handoff.
- **Type consistency:** `RankableCandidate` fields, `FoodSearchRanker.score/rank`, `SearchResult` cases/ids, `FoodDatabaseViewModel.mergeRankDedup/candidate/createFoodItem`, and `FoodItem.init(catalogId:source:)` order are used identically across T4–T8.
