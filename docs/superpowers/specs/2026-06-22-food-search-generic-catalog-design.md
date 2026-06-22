# Food Search Level-Up — Layer A: Generic-Food Catalog, Fast Search & Reranking

**Date:** 2026-06-22
**Status:** Design approved, pending spec review
**Scope:** Layer A only. AI/natural-language/photo logging ("Layer B") is explicitly a later follow-up and out of scope here.

## Problem

Logging a plain staple food fails today. Searching "Banane" returns Bananenchips, Bananenbrot and branded banana products — but no clean raw banana. Two root causes:

1. **OpenFoodFacts (OFF) is structurally the wrong tool for generic whole foods.** It is a crowdsourced *barcoded-product* database. Raw foods have no barcode, so "Banane"/"Apfel"/"Ei" exist only as scattered, duplicated, miscategorized branded entries. No endpoint or reranking produces a canonical "Banane, roh" — only bundling a real food-composition dataset does.
2. **Search feels slow and dumb.** The app uses the legacy `cgi/search.pl` endpoint (Perl/Mongo, officially "not recommended"), renders nothing locally-first (empty list while the network call runs behind a 300 ms debounce + 3 s throttle), and throws away every ranking signal — results show in raw OFF order, local search is naive `name.contains(q)` + alphabetical.

## Goals

- A plain "Banane" (and other common DACH staples) resolves **instantly, offline, and correctly** as the #1 result.
- Search feels fast: results appear on the first keystroke (local-first), remote results stream in and re-rank without a visible spinner-gap.
- The presentation is **seamless**: one ranked list, no per-row source badges; users cannot tell which row came from the bundled catalog vs OFF.
- No new infrastructure: no backend, no API keys, no recurring cost. Purely client-side work plus a bundled dataset.

## Non-Goals

- AI / natural-language / voice / photo logging (Layer B — future).
- Shipping the *entire* BLS dataset (~7,140 rows) — that re-introduces the noise problem. We ship a curated subset.
- Writing the curated foods into the user's SwiftData store at install. Generic foods become `FoodItem`s only when logged (mirrors the existing OFF flow).

## Locked Decisions

| Decision | Choice | Rationale |
|---|---|---|
| Generic-food data source | **BLS 4.0** (Bundeslebensmittelschlüssel, Max-Rubner-Institut) | German-native names, free under **CC BY 4.0** since Dec 2025 (attribution-only, app use permitted). Eliminates the translation problem USDA would impose. |
| Curated subset size | **~1,500** DACH staples | Large enough that there are almost no gaps → reinforces the "one big database that just finds everything" feel. Built semi-automatically by selecting whole BLS categories, not hand-picking each row. |
| On-device storage format | **Bundled JSON, loaded into memory at launch** | ~1,500 small records (~300–400 KB) → in-memory filtering per keystroke is microsecond-fast. No SQLite/FTS5, no new dependency. *(FTS5/SQLite is the documented upgrade path if we ever ship the full BLS.)* |
| Remote search endpoint | **Search-a-licious** (`search.openfoodfacts.org/search`), `cgi/search.pl` kept as fallback | Elasticsearch-backed, ~5 ms server-side; supports `langs`, `countries_tags`, `sort_by`, `fields`. No SLA → keep legacy as fallback. |
| Results presentation | **Single merged, relevance-ranked list. No source badges.** Uniform leading icons. ★ only marks user favorites (intent, not source). | Approved via mockups. Seamless = nothing reveals the catalog is curated. |
| Attribution | Quiet "Datenquellen: BLS / OpenFoodFacts" line in **Settings**. | Satisfies CC BY (credit MRI) without exposing per-row curation. BLS data is **never** labeled "from OpenFoodFacts" (that would be misattribution); it is simply not labeled at all. |

## Architecture & Components

### 1. Generic-Food Catalog

**Build pipeline (offline, reproducible, checked into repo):**
- `scripts/build_generic_foods.py` — reads the BLS 4.0 source spreadsheet, filters to a curated allowlist of SBLS codes / category prefixes, and emits `GabrielFuel/GabrielFuel/Resources/GenericFoods.json`.
- Per food it extracts: German name, per-100 (g or ml) `kcal`, `protein`, `carbs`, `fat`, `sugar`, `fiber`, `salt`, a stable `id` (SBLS code), an optional category tag (for the leading icon + genericness boost), and a sensible default serving (e.g. Banane → 1 Stück ≈ 120 g). Default servings come from a curated `servings.csv` keyed by SBLS code/category; foods without one fall back to a 100 g/ml base.
- The script is deterministic and re-runnable; only the script + curated allowlist/servings inputs are the source of truth, the JSON is a build artifact committed for the app bundle. The BLS source spreadsheet is **not** committed (license redistribution caution) — the script documents where to download it.

**`GenericFood` (value type):** mirrors the fields above. Pure struct, `Decodable`.

**`GenericFoodCatalog`:** loads `GenericFoods.json` once at app launch into an in-memory array plus a precomputed normalized-name index (see Ranker normalization). Exposes a synchronous `search(_ query: String) -> [GenericFood]` that filters on the normalized key. Injected as a singleton (matching `OpenFoodFactsService.shared`).

### 2. Search-a-licious Integration (`OpenFoodFactsService`)

- New primary path: `GET https://search.openfoodfacts.org/search` with
  `q=<query>`, `langs=de`, `countries_tags=en:germany`, `sort_by=-popularity_key`, `page_size=20`,
  `fields=product_name,code,nutriments,serving_size,image_front_small_url,categories_tags,nova_groups_tags,unique_scans_n,completeness`.
- Parse the new response shape: `{ hits: [...], count, ... }` (vs the legacy `{ products: [...] }`). Refactor `parseProduct` to read from a single product dict so both shapes share it.
- **Fallback:** on Search-a-licious failure (non-200, decode error, timeout), fall back to the existing `cgi/search.pl` path so search never hard-fails when the new host is degraded.
- **Extend `OFFProduct`** with the ranking signals currently discarded: `categoriesTags: [String]`, `novaGroup: Int?`, `uniqueScansN: Int?`, `completeness: Double?`. `parseProduct` populates them when present.
- **User-Agent fix:** change `"GabrielFuel iOS App"` → `"GabrielFuel/1.0 (gfelb@hotmail.com)"` (OFF's mandatory `AppName/Version (ContactEmail)` format; current string risks an IP ban).
- **Throttle:** drop the 3 s minimum interval. Rely on the ViewModel's debounce (~350 ms) + cancel-in-flight, which keeps a single user well under OFF's 10 req/min-per-IP search budget. Keep a light safety guard (e.g. min ~1 s between *fired* requests) so a pathological input can't burst.

### 3. `FoodSearchRanker` (pure, unit-testable)

A static scorer over a unified candidate list. Input: the query + an array of `RankableCandidate` (a lightweight projection of generic / local / OFF items carrying name, source, and available signals). Output: candidates sorted by descending score.

**Normalization (`normalize(_:)`)** for match keys: lowercase; fold umlauts (ä→ae, ö→oe, ü→ue, ß→ss); trim; strip a trailing German plural suffix (`-n`/`-en`) for the comparison key only (Bananen→Banane). Used both to build the catalog index and to normalize the query.

**Score = nameMatchScore + signalAdjustments:**
- `nameMatchScore`: exact normalized match ≫ prefix ≫ first-token match ≫ Jaccard token overlap ≫ substring. Higher tiers dominate lower ones.
- **Length / extra-token penalty:** each extra token beyond the query (and longer names) subtracts — this is what sinks "Bananenchips"/"Bananenbrot" below "Banane".
- **Source boost:** bundled-generic (catalog) and user favorites/recents get a boost on short generic queries.
- **Genericness:** NOVA-1 and fruit/vegetable category → boost; brand penalty when the query is a single generic word.
- **Popularity tiebreaker:** `log(1 + uniqueScansN)`, damped, breaks ties among similar names.
- **Completeness:** down-rank near-empty OFF entries.

Weights are constants in one place. A **golden-query fixture test** locks behavior (see Testing).

### 4. Merge + Local-First (`FoodDatabaseViewModel`)

- Introduce a unified `SearchResult` enum/struct wrapping `.generic(GenericFood)`, `.local(FoodItem)`, `.off(OFFProduct)` so the ranker and the UI operate on one list.
- **On each keystroke (synchronous):** query `GenericFoodCatalog` + local SwiftData, build candidates, rank, publish immediately. This is instant and works offline — no spinner.
- **Debounced (~350 ms) + cancel-in-flight:** fire Search-a-licious. On return, merge OFF hits into the candidate pool, **dedup**, re-rank, re-publish. The existing stale-response guard (`searchText == query`) is retained.
- **Dedup key:** prefer authoritative/local over remote duplicates. Match on: barcode, `offId`/`catalogId`, else normalized name + approx-equal kcal/100. A catalog "Banane" and an OFF "Banane" collapse to the catalog one; distinct foods stay separate.
- The naive `search(localItems:)` (`contains` + alphabetical) is replaced by feeding local items through the ranker.

### 5. UI (`AddFoodSheet`)

- **"Zuletzt verwendet"** and **"Favoriten"** sections (empty-query state) stay as-is.
- **Active search:** replace the separate "Lokal" / "OpenFoodFacts" sections with a **single "Treffer" list** rendered from the merged, ranked `[SearchResult]`.
- New unified `SearchResultRow`: uniform leading **category icon** (derived from the food's category/name — *not* OFF product photos, since photo-vs-icon would reveal the source), name, sub-line (per 100 g/ml or named serving), kcal. A ★ shows only for favorites. No source badge.
- `OFFSkeletonRow` still shows while the *remote* portion is in flight, but appended *below* the already-rendered local/catalog results (so the list never starts empty).
- Selecting any row routes through the existing portion-picker / quick-log flow. For a `.generic` result, materialize a `FoodItem` first (see Data Model).
- **Settings:** add a small footer/line under an "Über"/"Datenquellen" entry in `SettingsView`: "Nährwertdaten: Bundeslebensmittelschlüssel (BLS) 4.0 © Max-Rubner-Institut (CC BY 4.0) · OpenFoodFacts (ODbL)".

### 6. Data Model

- **`FoodSource`:** add `case generic = "generic"`. Additive — no existing row decodes to it, so no migration needed for reads. Update `AuditRegressionTests.allCasesForStability` (currently `[.manual, .openFoodFacts]`) and the locked-set assertion to include `.generic`.
- **`FoodItem`:** add `var catalogId: String?` (BLS SBLS code), optional → lightweight-migration safe. Mirrors `openFoodFactsId` and is used for dedup on re-log.
- **`createFoodItem(from: GenericFood, context:)`** in `FoodDatabaseViewModel`: mirror the existing OFF importer — dedup via `catalogId`, build serving options from the catalog default serving, set `source = .generic`. Generic foods enter the user's store only on log.

## Data Flow (search)

```
keystroke
  → (sync) GenericFoodCatalog.search + local SwiftData fetch
  → FoodSearchRanker.rank(candidates)           → publish list (instant, offline-safe)
  → debounce 350ms + cancel previous
      → Search-a-licious GET /search (fallback: cgi/search.pl)
      → parse hits → merge into candidate pool → dedup → rank → publish (re-render)
select row
  → .generic → createFoodItem(from:) → portion picker / quick-log
  → .local   → existing flow
  → .off     → existing createFoodItem(from: OFFProduct)
```

## Error Handling

- **Offline / remote failure:** local + catalog results still render. The remote section silently yields nothing (no error banner for cancellations); genuine rate-limit/down states keep the existing distinct messaging but never block the local-first list.
- **Search-a-licious down:** automatic fallback to `cgi/search.pl`; if both fail, local-first results remain.
- **Catalog load failure (corrupt/missing JSON):** log + degrade gracefully to local + OFF only (catalog search returns empty). App must not crash on a bad bundle resource.
- **Malformed BLS values:** handled at build time in the Python script (drop/flag rows missing energy), so the shipped JSON is always clean.

## Testing Strategy

- **Golden-query ranking test** (`FoodSearchRankerTests`): for queries `banane`, `apfel`, `ei`, `reis`, `magerquark`, `haferflocken`, `hähnchenbrust`, assert the generic catalog item ranks #1 over branded/processed decoys. This locks the "generic wins" behavior against weight-tuning regressions.
- **Normalization tests:** umlaut folding + plural stripping (`Bananen`→`Banane`, `Äpfel`→ matches `apfel`).
- **Search-a-licious parser tests:** decode a captured `hits[]` fixture into `OFFProduct`s incl. the new signal fields; legacy `products[]` fixture still parses (shared `parseProduct`).
- **Dedup tests:** catalog "Banane" + OFF "Banane" collapse; distinct foods don't.
- **Persisted-stability test:** updated `FoodSource` locked set includes `.generic`.
- **Catalog integrity test:** `GenericFoods.json` loads, every record has positive kcal and a non-empty German name, count is within expected range.

## Risks

- **Ranking weights are empirical.** Mitigated by the golden-query fixture (regression lock) and weights centralized in one place.
- **Search-a-licious has no SLA.** Mitigated by the `cgi/search.pl` fallback.
- **Curation effort / coverage gaps.** Mitigated by category-based selection (~1,500) and OFF filling the long tail; gaps are addable post-build.
- **BLS redistribution.** Ship the *derived* JSON (curated subset of values), not the raw spreadsheet; keep MRI attribution. The build script documents the download source rather than committing it.

## Future (Layer B — out of scope)

The bundled catalog becomes the **grounding layer** for AI logging: Claude parses free-text/voice/photo meals into candidate foods + portions, each resolved against this catalog/OFF for authoritative numbers. Requires a backend proxy for the Claude key + GDPR photo-consent — deferred.
