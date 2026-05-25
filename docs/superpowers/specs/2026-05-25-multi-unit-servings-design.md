# Multi-Unit Serving System — Design

**Date:** 2026-05-25
**Project:** GabrielFuel (iOS Calorie Tracker)
**Type:** Data-model + UX feature (Yazio-level portion entry)
**Builds on:** Stage 0–10 design-system port + audit (all on `main`)

---

## 1. Goal

Replace the coarse portion picker (fixed multipliers / fixed gram presets) with a precise, multi-unit serving system. A food can be logged in any of several named units — "g", "Portion", "Stück", "Glas", "EL" — each with a precise gram/ml equivalent the user controls. The amount is a free numeric entry with live kcal/macro recalculation.

This closes the precision gap a user hit: logging exactly 73 g (or 2 Stück) was impossible; only 0.5×/0.75×/1×… or 5/10/…/75/100 g presets were selectable.

---

## 2. Scope

**In scope:**
- Canonical per-100 nutrition base on `FoodItem` (replaces per-serving storage)
- `ServingOption` value type: named unit + precise gram/ml equivalent
- Schema baseline update (no custom migration — see §4)
- Lossless OpenFoodFacts import (OFF is per-100g natively)
- Custom-food serving editor in `NewFoodItemView` (presets + custom gram values)
- `PortionPickerCard` v3: unit menu + free numeric quantity + auto-focus + live gram-equivalent + add-validation
- `LogEntry` gains an optional `servingLabel` so the log row shows the chosen unit ("2 Stück", "73 g")
- `DummyDataSeeder` updated to the new model
- Tests for conversion math, OFF parsing, fresh-boot sanity

**Out of scope:**
- Custom `SchemaV1→V2` migration with frozen model snapshots (no shipped schema to migrate from; see §4)
- A global household-units library with built-in gram defaults (user sets exact grams per food — precision over convenience, per the chosen approach C)
- Per-food "last used amount" memory (deferred to a later iteration)
- Localized pluralization of unit labels (deliberate simplification, see §10)

---

## 3. Data Model

### 3.1 `FoodItem` (rewritten to per-100 base)

```swift
@Model
class FoodItem {
    var id: UUID
    var name: String

    // Canonical per-100 nutrition base.
    var caloriesPer100: Double
    var proteinPer100: Double?
    var carbsPer100: Double?
    var fatPer100: Double?
    /// "g" or "ml" — the physical unit the per-100 base + all gramEquivalents are in.
    var baseUnit: String

    /// Named serving units, each with a precise gram/ml equivalent.
    /// ALWAYS includes the base unit as the first entry (name == baseUnit, gramEquivalent == 1).
    var servingOptions: [ServingOption]
    /// Index into `servingOptions` pre-selected when the picker opens.
    var defaultServingIndex: Int

    var isFavorite: Bool
    var barcode: String?
    var openFoodFactsId: String?
    var imageURL: String?
    var source: FoodSource
    var createdAt: Date
    var updatedAt: Date

    init(/* … all of the above with sensible defaults … */) { … }
}
```

### 3.2 `ServingOption` (Codable value type)

```swift
/// A named serving unit with its precise gram/ml equivalent.
/// Stored as a Codable array on FoodItem — SwiftData persists Codable value
/// types natively, no separate @Model / relationship needed.
struct ServingOption: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String            // "g", "ml", "Portion", "Stück", "Glas", "EL", "TL", "Tasse"
    var gramEquivalent: Double  // grams (or ml) one unit of this serving represents
}
```

**Unification trick:** the raw base unit is itself a `ServingOption` (`name: baseUnit, gramEquivalent: 1`). The picker iterates `servingOptions` with no special-casing; "g" is just the option whose gramEquivalent is 1.

### 3.3 `LogEntry` (one additive optional field)

```swift
// Existing fields unchanged (foodName, calories, protein, carbs, fat, servings, mealType, date, …)
var servingLabel: String?   // NEW — the unit name chosen at log time ("Stück", "Portion", "g"). nil ⇒ legacy/"Portion".
```

`servings` keeps storing the **quantity** (e.g. 2 for "2 Stück", 73 for "73 g"). Display becomes `"\(formatQty(servings)) \(servingLabel ?? "Portion")"`.

### 3.4 Recipe / RecipeIngredient — unchanged

`RecipeIngredient` snapshots nutrition (`calories`/`protein`/`carbs`/`fat`) at add-time; `foodItem` is a weak ref that may go nil. Changing `FoodItem`'s schema therefore does **not** ripple into recipes. No changes needed there.

---

## 4. Schema Strategy — no custom migration

**Decision: update `SchemaV1` to the new clean shape as the launch baseline. No custom `SchemaV1→V2` migration stage.**

Rationale:
- A migration migrates between two *shipped* schemas. Nothing has shipped — there are zero real users.
- The only persisted data today is DEBUG dummy data (regenerates on wipe) and the developer's simulator test data.
- `GabrielFuelApp.init` already has a `wipe+retry` fallback: a catastrophic store mismatch wipes the local store and recreates it. This gracefully handles the one-time dev-data reset when the `FoodItem` shape changes.
- Building frozen `SchemaV1` model snapshots + a custom migration stage to convert dummy data that regenerates anyway is ceremony, not correctness.

Implementation:
- Update the `SchemaV1` enum's model list so it reflects the new `FoodItem`. `SchemaV1` remains `Version(1, 0, 0)` — it is the launch baseline.
- `AppMigrationPlan.schemas = [SchemaV1.self]`, `stages = []` (unchanged).
- The proper versioned-snapshot migration infrastructure stays a tracked v1.1 TODO (already noted in `GabrielFuelApp.swift`), to be built when the **first post-launch** schema change needs to preserve real user data.

**Pre-launch dev note:** on first run after this change, the existing simulator store will mismatch and be wiped; the DEBUG seeder repopulates. Zero real-user impact.

---

## 5. Conversion Math (single source of truth)

All computations derive from the per-100 base and a resolved gram amount.

```
resolvedGrams      = servingOption.gramEquivalent × quantity
kcal               = caloriesPer100 / 100 × resolvedGrams
protein (if set)   = proteinPer100  / 100 × resolvedGrams
carbs   (if set)   = carbsPer100    / 100 × resolvedGrams
fat     (if set)   = fatPer100      / 100 × resolvedGrams
```

Worked example (Pesto Rosso, 328 kcal/100g):
- Base: caloriesPer100 = 328, baseUnit "g"
- servingOptions: [ {"g", 1}, {"Portion", 50} ], defaultServingIndex = 1
- User picks "Portion", quantity 1 → grams 50 → 328/100 × 50 = **164 kcal** ✓
- User switches to "g", types 73 → grams 73 → 328/100 × 73 = **239 kcal** ✓

For converting legacy per-serving values (used only by the DummyDataSeeder and any internal helper, NOT a migration):
```
caloriesPer100 = caloriesPerServing / servingSize × 100   (macros analogous)
```

---

## 6. `PortionSource` (rewrite)

`PortionSource` normalizes a `FoodItem` or an `OFFProduct` into the picker's input. Rewritten around the per-100 base:

```swift
struct PortionSource: Equatable {
    let displayName: String
    let caloriesPer100: Double
    let proteinPer100: Double?
    let carbsPer100: Double?
    let fatPer100: Double?
    let baseUnit: String              // "g" | "ml"
    let servingOptions: [ServingOption]
    let defaultServingIndex: Int

    /// Totals for an absolute gram/ml amount.
    func totals(grams: Double) -> (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        (
            kcal:    caloriesPer100 / 100 * grams,
            protein: proteinPer100.map { $0 / 100 * grams },
            carbs:   carbsPer100.map   { $0 / 100 * grams },
            fat:     fatPer100.map     { $0 / 100 * grams }
        )
    }
}

extension PortionSource {
    init(foodItem: FoodItem) { … }      // direct field copy
    init(offProduct: OFFProduct) { … }  // see §8
}
```

---

## 7. `PortionPickerCard` v3

### 7.1 Output contract

The picker mutates a single binding:

```swift
struct PortionSelection: Equatable {
    var optionIndex: Int   // index into source.servingOptions
    var quantity: Double    // free-entered amount
}
```

`@Binding var selection: PortionSelection`. The caller resolves:
```swift
let opt   = source.servingOptions[min(selection.optionIndex, source.servingOptions.count - 1)]
let grams = opt.gramEquivalent * selection.quantity
let t     = source.totals(grams: grams)
let label = opt.name                     // → LogEntry.servingLabel
let qty   = selection.quantity           // → LogEntry.servings
```

`optionIndex` is always clamped to valid bounds on read (defends against a food whose options changed).

### 7.2 UI

- **Reference line**: "100 g = \(Int(caloriesPer100)) kcal" (or ml).
- **Unit selector**: a horizontal control over `servingOptions`. If ≤ 3 options → segmented `Picker`; if > 3 → a `Menu` button showing the selected unit (avoids cramped segments).
- **Quantity field**: free `TextField`, `.decimalPad`, comma-or-dot tolerant. **Auto-focused on appear with text pre-selected** so the user types immediately.
- **Live gram-equivalent line**: "= \(formatGrams(grams)) \(baseUnit)" under the field (e.g. "= 75 g"). Hidden when the selected unit *is* the base unit (redundant there).
- **Quick chips**: small presets relative to the selected unit — `[0.5, 1, 2]` for non-gram units; `[50, 100, 150]` style for the base unit. Tapping sets quantity + dismisses keyboard.
- **Live totals row**: big kcal + P/KH/F chips (existing `totalsRow`), animated.
- **Keyboard toolbar**: "Fertig" to dismiss.

### 7.3 Validation

The presenting sheet's "Hinzufügen"/"Speichern" button is **disabled when `quantity ≤ 0`** (or the field is empty / unparseable). Prevents 0-kcal phantom entries.

---

## 8. OpenFoodFacts Import (lossless)

`OFFProduct` already exposes per-100g values → store them directly, no projection:

```swift
init(offProduct p: OFFProduct) {
    caloriesPer100 = p.caloriesPer100g
    proteinPer100  = p.proteinPer100g
    carbsPer100    = p.carbsPer100g
    fatPer100      = p.fatPer100g

    let parsed = Self.parseServing(p.servingSize)   // (grams: Double?, baseUnit: String, unitLabel: String?)
    baseUnit = parsed.baseUnit                        // "g" / "ml" / fallback "g"

    var options = [ServingOption(name: baseUnit, gramEquivalent: 1)]
    if let g = parsed.grams, g > 0 {
        options.append(ServingOption(name: parsed.unitLabel ?? "Portion", gramEquivalent: g))
        defaultServingIndex = 1          // pre-select the named portion
    } else {
        defaultServingIndex = 0
    }
    servingOptions = options
}
```

`parseServing` handles "30g", "30 g", "1 biscuit (30g)", "250 ml", and nil (→ no named portion, base unit only). When the OFF FoodItem is persisted (the existing "copy OFF hit into local DB" behavior), the same `caloriesPer100` + `servingOptions` are stored.

---

## 9. Custom-Food Editor (`NewFoodItemView`)

- **Nutrition base input**: user enters values either "pro 100 \(unit)" or "pro Portion (\(size) \(unit))". A small segmented toggle picks which; if per-portion, we convert to per-100 on save via §5. Default mode: per-100 (the honest base).
- **Base unit**: `g` / `ml` toggle.
- **Serving editor**: a list of `ServingOption` rows. The base unit row (g/ml, gramEquivalent 1) is implicit and not editable/deletable. "+ Einheit" presents a preset menu (Portion / Stück / Glas / Tasse / EL / TL / Handvoll) → user enters the exact gram value for that unit. Rows are editable + swipe-deletable.
- **Default unit**: a checkmark marks which serving is `defaultServingIndex`; defaults to the first named serving, else the base unit.
- Validation: name non-empty, caloriesPer100 ≥ 0, every ServingOption gramEquivalent > 0.

---

## 10. Log Paths

- **AddFoodSheet** (local + OFF picker) and **EditLogEntrySheet**: present `PortionPickerCard` v3, bind `PortionSelection`, gate the confirm button on validity, and on confirm build a `LogEntry` with resolved totals + `servings = quantity` + `servingLabel = option.name`.
- **`LogEntryRow`** (in MealSlotView): display `"\(formatQty(entry.servings)) \(entry.servingLabel ?? "Portion")"`. Examples: "2 Stück", "73 g", "1,5 Portion".
- **Pluralization**: none. "2 Stück", "1,5 Portion", "200 g" read fine colloquially in German. Deliberate simplification — localized plural rules are out of scope.
- `formatQty` strips trailing zeros: 1 → "1", 1.5 → "1,5", 73 → "73".

---

## 11. `DummyDataSeeder` update

Rebuild the seeded `FoodItem`s in the new shape: per-100 values + `servingOptions`. Examples:
- "Bio Apfel": caloriesPer100 ≈ 52, baseUnit "g", options [ {"g",1}, {"Stück", 180} ], default → Stück
- "Hähnchen Brust": caloriesPer100 165, options [ {"g",1}, {"Portion", 150} ], default → Portion
- "Vollkorn Brot": caloriesPer100 247, options [ {"g",1}, {"Scheibe", 45} ], default → Scheibe

Seeded `LogEntry`s set `servingLabel` accordingly so the Home meal slots demonstrate the multi-unit display.

---

## 12. Testing

- **ServingOption math** (`PortionSource.totals(grams:)`): per-100 × grams/100 for kcal + each macro; nil macros stay nil.
- **Selection resolution**: optionIndex + quantity → correct grams → correct totals (Pesto example: Portion×1 = 164, g×73 = 239).
- **OFF parse** (`parseServing` → `(grams: Double?, baseUnit: String, unitLabel: String?)`): "30g" → (30,"g",nil); "1 biscuit (30g)" → (30,"g","Portion"); "250 ml" → (250,"ml",nil); nil → (nil,"g",nil).
- **OFF import**: per-100 copied verbatim (no projection drift); named portion appended; defaultServingIndex correct.
- **Fresh-boot sanity**: a brand-new ModelContainer on the new schema initializes without error (guards the §4 baseline-schema claim).
- **Bounds safety**: optionIndex beyond array count clamps without crash.
- No migration test (no migration exists).

Target: existing 93 tests stay green; new tests added on top.

---

## 13. Staging (plan will detail tasks)

1. **Model + schema**: `ServingOption`, rewrite `FoodItem` to per-100, add `LogEntry.servingLabel`, update `SchemaV1` model list. Build + fresh-boot test.
2. **PortionSource + conversion + tests**.
3. **OFF import** → per-100 + `parseServing` + tests.
4. **PortionPickerCard v3** (unit menu, quantity, auto-focus, gram-equivalent, validation, chips).
5. **NewFoodItemView serving editor**.
6. **Log paths**: AddFoodSheet, EditLogEntrySheet, LogEntryRow display.
7. **DummyDataSeeder** new shape.
8. **Smoke-test** with screenshots (Pesto-style precise entry + multi-unit display in meal slots).

Each stage: build + tests green + commit. Spec/code reviews per stage.

---

## 14. Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| SwiftData rejects `[ServingOption]` Codable array property | Low | SwiftData persists Codable value types; verified pattern. Fresh-boot test in Stage 1 catches it immediately. |
| Touching `FoodItem` ripples into many files (every nutrition read) | Medium | Grep all `caloriesPerServing`/`servingSize`/`servingUnit` call sites up front; update each per-stage; build after each stage catches breaks immediately. |
| OFF products with weird/no serving strings | Medium | `parseServing` falls back to base-unit-only; covered by tests. |
| `optionIndex` out of bounds after a food's options change | Low | Always clamp on read (§7.1). Tested. |
| Dev loses current simulator data on first run | Certain (intended) | DEBUG seeder repopulates; zero real users. Documented in §4. |

---

## 15. Out-of-scope / follow-ups

- Proper versioned-snapshot `SchemaV2` migration — v1.1, when the first post-launch schema change needs to preserve real data (existing TODO in `GabrielFuelApp`).
- Per-food "last used amount" memory.
- Localized unit pluralization.
- A shared household-units library with default conversions (rejected: imprecise; user sets exact grams per food).
