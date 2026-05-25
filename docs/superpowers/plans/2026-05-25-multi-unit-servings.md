# Multi-Unit Serving System — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace coarse portion presets with precise multi-unit serving entry — a food can be logged in any named unit (g, Portion, Stück, Glas, …) each with a user-controlled exact gram equivalent, with free numeric quantity + live recalculation.

**Architecture:** `FoodItem` stores a canonical per-100 nutrition base + a `[ServingOption]` array (each = name + gramEquivalent). Per-serving values become *computed read-only accessors* derived from per-100 × the default serving, so the ~40 existing read sites keep working unchanged; only create/edit/import paths are rewritten. No custom schema migration (no shipped schema; dev store wipes once via the existing fallback).

**Tech Stack:** Swift 5.9+, SwiftUI, SwiftData, iOS 17+. XCTest. No new dependencies.

**Spec:** [`docs/superpowers/specs/2026-05-25-multi-unit-servings-design.md`](../specs/2026-05-25-multi-unit-servings-design.md)

---

## Conventions

- **BUILD**:
  ```bash
  xcodebuild -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' build 2>&1 | tail -5
  ```
  Expected: `** BUILD SUCCEEDED **`
- **TEST**:
  ```bash
  xcodebuild test -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -10
  ```
  Baseline before this plan: 93 tests, 1 skipped, 0 failures.
- **pbxproj**: project is NOT file-system-synchronized. New `.swift` files need manual registration in `project.pbxproj` (PBXBuildFile, PBXFileReference, owning PBXGroup, PBXSourcesBuildPhase). Last-used ID prefixes were `AAA071`/`BBB071`; continue from `AAA072`. Test files register against the `GabrielFuelTests` target.
- Commit messages: `feat:`/`refactor:`/`test:` prefix, imperative, brief.

---

## File Structure

### New files
```
GabrielFuel/GabrielFuel/Models/ServingOption.swift     # Codable value type {name, gramEquivalent}
GabrielFuelTests/ServingMathTests.swift                # conversion + parse tests
```

### Modified files
```
GabrielFuel/GabrielFuel/Models/FoodItem.swift          # per-100 base + servingOptions + computed accessors
GabrielFuel/GabrielFuel/Models/LogEntry.swift          # + servingLabel: String?
GabrielFuel/GabrielFuel/GabrielFuelApp.swift           # SchemaV1 model list (shape note only; list unchanged)
GabrielFuel/GabrielFuel/Helpers/PortionSource.swift    # per-100 rewrite + parseServing
GabrielFuel/GabrielFuel/ViewModels/FoodDatabaseViewModel.swift  # OFF import → per-100
GabrielFuel/GabrielFuel/Views/Home/PortionPickerCard.swift      # v3 UI + PortionSelection contract
GabrielFuel/GabrielFuel/Views/Home/AddFoodSheet.swift           # picker binding + log build + validation
GabrielFuel/GabrielFuel/Views/Home/EditLogEntrySheet.swift      # picker binding
GabrielFuel/GabrielFuel/Views/Home/NewFoodItemView.swift        # per-100 + serving editor
GabrielFuel/GabrielFuel/Views/Home/MealSlotView.swift           # LogEntryRow servingLabel display
GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodItemDetailView.swift  # edit form rewrite (per-100 + servings)
GabrielFuel/GabrielFuel/Helpers/DummyDataSeeder.swift           # new FoodItem shape
```

### Unchanged (work via computed accessors — DO NOT edit)
`Helpers/NutritionCalculator.swift`, `Views/FoodDatabase/RecipeBuilderView.swift`, `Views/FoodDatabase/LogRecipeSheet.swift`, `Models/Recipe.swift`, `Models/RecipeIngredient.swift`. These read `foodItem.caloriesPerServing` / `.servingSize` / `.servingUnit`, which remain valid computed properties.

---

# Stage 1 — Model + Schema

## Task 1.1: Add `ServingOption` value type

**Files:** Create `GabrielFuel/GabrielFuel/Models/ServingOption.swift`; Test `GabrielFuelTests/ServingMathTests.swift`

- [ ] **Step 1: Create `ServingOption.swift`**
  ```swift
  import Foundation

  /// A named serving unit with its precise gram/ml equivalent.
  /// Persisted as a Codable array on FoodItem (SwiftData stores Codable value types natively).
  struct ServingOption: Codable, Hashable, Identifiable {
      var id: UUID
      var name: String            // "g", "ml", "Portion", "Stück", "Glas", "EL", "TL", "Tasse"
      var gramEquivalent: Double  // grams (or ml) one unit of this serving represents

      init(id: UUID = UUID(), name: String, gramEquivalent: Double) {
          self.id = id
          self.name = name
          self.gramEquivalent = gramEquivalent
      }
  }
  ```

- [ ] **Step 2: Register `ServingOption.swift` in pbxproj** (PBXBuildFile `AAA072`, PBXFileReference `BBB072`, Models group, Sources phase).

- [ ] **Step 3: Create the test file with a smoke test**
  ```swift
  import XCTest
  @testable import GabrielFuel

  final class ServingMathTests: XCTestCase {
      func test_servingOption_storesNameAndGramEquivalent() {
          let o = ServingOption(name: "Stück", gramEquivalent: 30)
          XCTAssertEqual(o.name, "Stück")
          XCTAssertEqual(o.gramEquivalent, 30, accuracy: 0.0001)
      }
  }
  ```

- [ ] **Step 4: Register `ServingMathTests.swift`** in pbxproj against the `GabrielFuelTests` target.

- [ ] **Step 5: BUILD + TEST.** Expected: build succeeds, 94 tests (93 + 1 new), 0 failures.

- [ ] **Step 6: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Models/ServingOption.swift GabrielFuelTests/ServingMathTests.swift GabrielFuel/GabrielFuel.xcodeproj/project.pbxproj
  git commit -m "feat: add ServingOption value type"
  ```

---

## Task 1.2: Rewrite `FoodItem` to per-100 base + computed per-serving accessors

**Files:** Modify `GabrielFuel/GabrielFuel/Models/FoodItem.swift`

The keystone. Store per-100; expose per-serving as computed read-only so existing read sites keep working.

- [ ] **Step 1: Replace the `FoodItem` class body** (keep the `FoodSource` enum at top unchanged):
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
      /// "g" or "ml" — physical unit of the per-100 base and all gramEquivalents.
      var baseUnit: String

      /// Named serving units. ALWAYS includes the base unit first (name == baseUnit, gramEquivalent == 1).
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

      init(
          id: UUID = UUID(),
          name: String,
          caloriesPer100: Double,
          baseUnit: String = "g",
          proteinPer100: Double? = nil,
          carbsPer100: Double? = nil,
          fatPer100: Double? = nil,
          servingOptions: [ServingOption]? = nil,
          defaultServingIndex: Int = 0,
          isFavorite: Bool = false,
          barcode: String? = nil,
          openFoodFactsId: String? = nil,
          imageURL: String? = nil,
          source: FoodSource = .manual
      ) {
          self.id = id
          self.name = name
          self.caloriesPer100 = caloriesPer100
          self.baseUnit = baseUnit
          self.proteinPer100 = proteinPer100
          self.carbsPer100 = carbsPer100
          self.fatPer100 = fatPer100
          // Guarantee the base unit is always present as the first option.
          let base = ServingOption(name: baseUnit, gramEquivalent: 1)
          var opts = servingOptions ?? []
          if opts.first?.gramEquivalent != 1 || opts.first?.name != baseUnit {
              opts.insert(base, at: 0)
          }
          self.servingOptions = opts
          self.defaultServingIndex = min(max(defaultServingIndex, 0), opts.count - 1)
          self.isFavorite = isFavorite
          self.barcode = barcode
          self.openFoodFactsId = openFoodFactsId
          self.imageURL = imageURL
          self.source = source
          self.createdAt = Date()
          self.updatedAt = Date()
      }

      // MARK: - Derived convenience (read-only). Single source of truth is the per-100 base.
      // These keep existing call sites (NutritionCalculator, RecipeBuilderView, AddFoodSheet
      // display, DummyDataSeeder logging) working without change. Computed → not persisted.

      /// The serving used as reference for the per-serving accessors below (bounds-safe).
      var defaultServing: ServingOption {
          guard !servingOptions.isEmpty else { return ServingOption(name: baseUnit, gramEquivalent: 1) }
          let idx = min(max(defaultServingIndex, 0), servingOptions.count - 1)
          return servingOptions[idx]
      }
      var servingSize: Double { defaultServing.gramEquivalent }
      var servingUnit: String { defaultServing.name }
      var caloriesPerServing: Double { caloriesPer100 / 100 * servingSize }
      var proteinPerServing: Double? { proteinPer100.map { $0 / 100 * servingSize } }
      var carbsPerServing: Double? { carbsPer100.map { $0 / 100 * servingSize } }
      var fatPerServing: Double? { fatPer100.map { $0 / 100 * servingSize } }

      /// Totals for an absolute gram/ml amount of this food.
      func totals(grams: Double) -> (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
          (
              kcal:    caloriesPer100 / 100 * grams,
              protein: proteinPer100.map { $0 / 100 * grams },
              carbs:   carbsPer100.map   { $0 / 100 * grams },
              fat:     fatPer100.map     { $0 / 100 * grams }
          )
      }
  }
  ```

- [ ] **Step 2: BUILD.** Expect failures ONLY in the write/create sites we will fix in later tasks: `NewFoodItemView.swift`, `FoodItemDetailView.swift`, `FoodDatabaseViewModel.swift`, `DummyDataSeeder.swift`, and `PortionSource.swift` (the `init(foodItem:)` reads removed stored fields — but the computed accessors keep the same names so PortionSource may still compile; verify). Read-only sites (NutritionCalculator, RecipeBuilderView, LogRecipeSheet, AddFoodSheet display, EditLogEntrySheet) should still compile via the computed accessors.

  **Do not fix the failures yet** beyond confirming they are only in the expected create/write files. Note them.

- [ ] **Step 3: Commit (WIP — model only)** — commit even though dependent files don't yet compile, so the model change is isolated:
  ```bash
  git add GabrielFuel/GabrielFuel/Models/FoodItem.swift
  git commit -m "refactor(model): FoodItem per-100 base + servingOptions + computed per-serving accessors"
  ```
  (If the team prefers green-only commits, fold Tasks 1.2–1.7 into one commit at the end of Stage 1. Either is acceptable; the staged approach isolates the model diff for review.)

---

## Task 1.3: Add `LogEntry.servingLabel`

**Files:** Modify `GabrielFuel/GabrielFuel/Models/LogEntry.swift`

- [ ] **Step 1: Add the property** (near the other stored fields):
  ```swift
  /// Unit name chosen at log time ("Stück", "Portion", "g"). nil ⇒ legacy/"Portion".
  var servingLabel: String?
  ```

- [ ] **Step 2: Add it to the initializer** with a default:
  ```swift
  // in init signature:
  servingLabel: String? = nil,
  // in init body:
  self.servingLabel = servingLabel
  ```
  Find the existing `init` and thread the parameter through; default `nil` keeps all existing `LogEntry(...)` call sites compiling.

- [ ] **Step 3: BUILD.** Same expected create-site failures as Task 1.2; LogEntry change itself compiles.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Models/LogEntry.swift
  git commit -m "feat(model): LogEntry.servingLabel for multi-unit display"
  ```

---

## Task 1.4: Update SchemaV1 note + verify fresh boot

**Files:** Modify `GabrielFuel/GabrielFuel/GabrielFuelApp.swift` (comment/note only — the `SchemaV1.models` list already references the model *types*, whose shapes changed; no list edit needed). Test `GabrielFuelTests/ServingMathTests.swift`.

- [ ] **Step 1: Read `GabrielFuelApp.swift`.** Confirm `SchemaV1.models` lists `FoodItem.self`, `LogEntry.self`, etc. by type — so the changed shapes are picked up automatically. Update the doc-comment above `SchemaV1` to note: "SchemaV1 is the launch baseline; FoodItem uses the per-100 model as of 2026-05-25." No code change to the model list.

- [ ] **Step 2: Add a fresh-boot sanity test** to `ServingMathTests.swift`:
  ```swift
  import SwiftData

  func test_freshContainer_initializesWithNewSchema() throws {
      let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                           UserSettings.self, Recipe.self, RecipeIngredient.self,
                           WaterEntry.self, WeeklyCheckin.self])
      let config = ModelConfiguration(isStoredInMemoryOnly: true)
      let container = try ModelContainer(for: schema, configurations: config)
      let ctx = ModelContext(container)
      let food = FoodItem(name: "Test", caloriesPer100: 200,
                          servingOptions: [ServingOption(name: "Portion", gramEquivalent: 50)],
                          defaultServingIndex: 1)
      ctx.insert(food)
      try ctx.save()
      let fetched = try ctx.fetch(FetchDescriptor<FoodItem>())
      XCTAssertEqual(fetched.count, 1)
      XCTAssertEqual(fetched.first?.servingOptions.count, 2) // base "g" auto-inserted + "Portion"
      XCTAssertEqual(fetched.first?.servingOptions.first?.name, "g")
      XCTAssertEqual(fetched.first?.defaultServingIndex, 1)
  }
  ```
  (Verify the exact model-type list against `GabrielFuelApp.swift`'s schema; adjust the array to match the project's real model set.)

- [ ] **Step 3: This test will only compile/pass after Stage 1's create-site fixes land** (the FoodItem initializer is new). Defer running it to the end of Stage 1; for now ensure it's written.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/GabrielFuelApp.swift GabrielFuelTests/ServingMathTests.swift
  git commit -m "test: fresh-container boot on per-100 schema + SchemaV1 baseline note"
  ```

---

# Stage 2 — PortionSource rewrite + conversion tests

## Task 2.1: Rewrite `PortionSource` around per-100 + add `parseServing`

**Files:** Modify `GabrielFuel/GabrielFuel/Helpers/PortionSource.swift`; Test `GabrielFuelTests/ServingMathTests.swift`

- [ ] **Step 1: Replace `PortionSource.swift`** with:
  ```swift
  import Foundation

  /// Normalised view of a food for the portion picker. Backed by a per-100 base
  /// + a list of named serving options (g/ml always present as gramEquivalent 1).
  struct PortionSource: Equatable {
      let displayName: String
      let caloriesPer100: Double
      let proteinPer100: Double?
      let carbsPer100: Double?
      let fatPer100: Double?
      let baseUnit: String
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

      /// Bounds-safe option lookup.
      func option(at index: Int) -> ServingOption {
          guard !servingOptions.isEmpty else { return ServingOption(name: baseUnit, gramEquivalent: 1) }
          return servingOptions[min(max(index, 0), servingOptions.count - 1)]
      }
  }

  extension PortionSource {
      init(foodItem: FoodItem) {
          displayName = foodItem.name
          caloriesPer100 = foodItem.caloriesPer100
          proteinPer100 = foodItem.proteinPer100
          carbsPer100 = foodItem.carbsPer100
          fatPer100 = foodItem.fatPer100
          baseUnit = foodItem.baseUnit
          servingOptions = foodItem.servingOptions
          defaultServingIndex = foodItem.defaultServingIndex
      }

      init(offProduct product: OFFProduct) {
          displayName = product.name
          caloriesPer100 = product.caloriesPer100g
          proteinPer100 = product.proteinPer100g
          carbsPer100 = product.carbsPer100g
          fatPer100 = product.fatPer100g

          let parsed = PortionSource.parseServing(product.servingSize)
          baseUnit = parsed.baseUnit
          var opts = [ServingOption(name: parsed.baseUnit, gramEquivalent: 1)]
          if let g = parsed.grams, g > 0 {
              opts.append(ServingOption(name: parsed.unitLabel ?? "Portion", gramEquivalent: g))
              defaultServingIndex = 1
          } else {
              defaultServingIndex = 0
          }
          servingOptions = opts
      }

      /// Parses an OFF serving string into a gram amount + base unit + optional named-unit label.
      /// "30g" → (30, "g", nil); "1 biscuit (30g)" → (30, "g", "Portion"); "250 ml" → (250, "ml", nil);
      /// nil/unparseable → (nil, "g", nil).
      static func parseServing(_ s: String?) -> (grams: Double?, baseUnit: String, unitLabel: String?) {
          guard let s = s, !s.isEmpty else { return (nil, "g", nil) }
          let lower = s.lowercased()
          let isMl = lower.contains("ml") || lower.contains("milliliter") || lower.contains("millilitre")
          let baseUnit = isMl ? "ml" : "g"
          // Extract the LAST number in the string (handles "1 biscuit (30g)" → 30).
          let numberMatches = s.matches(of: /[0-9]+([.,][0-9]+)?/)
          let grams: Double? = numberMatches.last
              .flatMap { Double(s[$0.range].replacingOccurrences(of: ",", with: ".")) }
          // If the string has letters beyond the unit (e.g. "biscuit"), it's a named portion.
          let hasNamedUnit = s.contains("(")
          let unitLabel: String? = hasNamedUnit ? "Portion" : nil
          return (grams, baseUnit, unitLabel)
      }
  }
  ```

- [ ] **Step 2: Add conversion + parse tests** to `ServingMathTests.swift`:
  ```swift
  func test_totals_per100TimesGrams() {
      let src = PortionSource(displayName: "Pesto", caloriesPer100: 328,
          proteinPer100: 2, carbsPer100: 12, fatPer100: 28, baseUnit: "g",
          servingOptions: [ServingOption(name: "g", gramEquivalent: 1),
                           ServingOption(name: "Portion", gramEquivalent: 50)],
          defaultServingIndex: 1)
      let t1 = src.totals(grams: 50)
      XCTAssertEqual(t1.kcal, 164, accuracy: 0.01)     // Portion ×1
      let t2 = src.totals(grams: 73)
      XCTAssertEqual(t2.kcal, 239.44, accuracy: 0.01)  // 73 g
      XCTAssertEqual(t2.fat ?? 0, 20.44, accuracy: 0.01)
  }

  func test_parseServing_variants() {
      XCTAssertEqual(PortionSource.parseServing("30g").grams, 30)
      XCTAssertEqual(PortionSource.parseServing("30g").baseUnit, "g")
      XCTAssertNil(PortionSource.parseServing("30g").unitLabel)
      XCTAssertEqual(PortionSource.parseServing("1 biscuit (30g)").grams, 30)
      XCTAssertEqual(PortionSource.parseServing("1 biscuit (30g)").unitLabel, "Portion")
      XCTAssertEqual(PortionSource.parseServing("250 ml").baseUnit, "ml")
      XCTAssertEqual(PortionSource.parseServing("250 ml").grams, 250)
      XCTAssertNil(PortionSource.parseServing(nil).grams)
      XCTAssertEqual(PortionSource.parseServing(nil).baseUnit, "g")
  }

  func test_option_atIndex_clampsBounds() {
      let src = PortionSource(displayName: "X", caloriesPer100: 100, proteinPer100: nil,
          carbsPer100: nil, fatPer100: nil, baseUnit: "g",
          servingOptions: [ServingOption(name: "g", gramEquivalent: 1)], defaultServingIndex: 0)
      XCTAssertEqual(src.option(at: 99).name, "g")  // clamped, no crash
      XCTAssertEqual(src.option(at: -5).name, "g")
  }
  ```

- [ ] **Step 3: BUILD + TEST.** PortionSource compiles (reads new FoodItem fields). The 3 new tests pass. The fresh-boot test (Task 1.4) still won't pass until create sites are fixed — that's expected; note which tests are green.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Helpers/PortionSource.swift GabrielFuelTests/ServingMathTests.swift
  git commit -m "refactor(portion): PortionSource per-100 + parseServing; conversion tests"
  ```

---

# Stage 3 — OFF import → per-100

## Task 3.1: Rewrite `FoodDatabaseViewModel` OFF→FoodItem mapping

**Files:** Modify `GabrielFuel/GabrielFuel/ViewModels/FoodDatabaseViewModel.swift` (lines ~70–90)

- [ ] **Step 1: Read the current `createFoodItem(from product:)`** (or similarly named) function at lines ~70–90. It currently projects per-100g onto a serving.

- [ ] **Step 2: Replace it** to build the per-100 FoodItem with serving options:
  ```swift
  // Build a FoodItem from an OFF product using the per-100 base directly (lossless).
  let parsed = PortionSource.parseServing(product.servingSize)
  var options = [ServingOption(name: parsed.baseUnit, gramEquivalent: 1)]
  var defaultIndex = 0
  if let g = parsed.grams, g > 0 {
      options.append(ServingOption(name: parsed.unitLabel ?? "Portion", gramEquivalent: g))
      defaultIndex = 1
  }
  let item = FoodItem(
      name: product.name,
      caloriesPer100: product.caloriesPer100g,
      baseUnit: parsed.baseUnit,
      proteinPer100: product.proteinPer100g,
      carbsPer100: product.carbsPer100g,
      fatPer100: product.fatPer100g,
      servingOptions: options,
      defaultServingIndex: defaultIndex,
      barcode: product.barcode,
      openFoodFactsId: product.offId,
      imageURL: product.imageURL,
      source: .openFoodFacts
  )
  ```
  (Match the surrounding function signature / return. Remove the old `servingSize`/`servingUnit` local-var projection block.)

- [ ] **Step 3: BUILD.** FoodDatabaseViewModel now compiles.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/ViewModels/FoodDatabaseViewModel.swift
  git commit -m "refactor(off): import OpenFoodFacts as per-100 + parsed serving option"
  ```

---

# Stage 4 — PortionPickerCard v3

## Task 4.1: Rewrite `PortionPickerCard` with multi-unit + free entry

**Files:** Modify `GabrielFuel/GabrielFuel/Views/Home/PortionPickerCard.swift`

- [ ] **Step 1: Add the selection value type** at top of the file:
  ```swift
  struct PortionSelection: Equatable {
      var optionIndex: Int
      var quantity: Double
  }
  ```

- [ ] **Step 2: Replace the `PortionPickerCard` struct** with:
  ```swift
  struct PortionPickerCard: View {
      let source: PortionSource
      @Binding var selection: PortionSelection

      @State private var quantityText: String = ""
      @State private var didInit = false
      @FocusState private var quantityFocused: Bool

      private var option: ServingOption { source.option(at: selection.optionIndex) }
      private var quantity: Double { Double(quantityText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
      private var grams: Double { option.gramEquivalent * quantity }
      private var totals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
          source.totals(grams: grams)
      }
      private var quickValues: [Double] {
          isBaseUnit ? [50, 100, 150] : [0.5, 1, 2]
      }
      private var isBaseUnit: Bool { option.gramEquivalent == 1 }

      var body: some View {
          VStack(alignment: .leading, spacing: 14) {
              HStack {
                  Text("100 \(source.baseUnit) = \(Int(source.caloriesPer100)) kcal")
                      .font(.appCaption).foregroundStyle(Color.textSecondary)
                  Spacer()
              }

              unitSelector

              HStack(spacing: 10) {
                  TextField(isBaseUnit ? "100" : "1", text: $quantityText)
                      .keyboardType(.decimalPad)
                      .focused($quantityFocused)
                      .font(.appNumericLg)
                      .foregroundStyle(Color.textPrimary)
                      .multilineTextAlignment(.center)
                      .frame(maxWidth: .infinity)
                      .padding(.vertical, 12)
                      .background(
                          RoundedRectangle(cornerRadius: 12, style: .continuous)
                              .fill(Color.bgTertiary)
                              .overlay(
                                  RoundedRectangle(cornerRadius: 12, style: .continuous)
                                      .strokeBorder(quantityFocused ? Color.seaGlass : Color.clear, lineWidth: 1)
                              )
                      )
                  Text(option.name)
                      .font(.appHeadline).foregroundStyle(Color.textSecondary)
              }

              if !isBaseUnit {
                  Text("= \(formatGrams(grams)) \(source.baseUnit)")
                      .font(.appCaption).foregroundStyle(Color.textTertiary)
              }

              HStack(spacing: 8) {
                  ForEach(quickValues, id: \.self) { v in
                      Button {
                          quantityText = formatAmount(v)
                          quantityFocused = false
                      } label: {
                          Text(quickLabel(v))
                              .font(.appPill).tracking(0.3)
                              .foregroundStyle(isSelected(v) ? .white : Color.seaGlass)
                              .frame(maxWidth: .infinity).padding(.vertical, 8)
                              .background(Capsule().fill(isSelected(v) ? Color.seaGlass : Color.seaGlass.opacity(0.12)))
                      }
                      .buttonStyle(.plain)
                  }
              }

              totalsRow
          }
          .onChange(of: quantityText) { _, _ in selection.quantity = quantity }
          .onChange(of: selection.optionIndex) { _, _ in /* unit changed; keep quantity */ }
          .onAppear(perform: initialize)
          .toolbar {
              ToolbarItemGroup(placement: .keyboard) {
                  Spacer()
                  Button("Fertig") { quantityFocused = false }
                      .font(.appHeadline).foregroundStyle(Color.seaGlass)
              }
          }
      }

      @ViewBuilder
      private var unitSelector: some View {
          if source.servingOptions.count <= 3 {
              Picker("Einheit", selection: $selection.optionIndex) {
                  ForEach(source.servingOptions.indices, id: \.self) { i in
                      Text(source.servingOptions[i].name).tag(i)
                  }
              }
              .pickerStyle(.segmented)
          } else {
              Menu {
                  ForEach(source.servingOptions.indices, id: \.self) { i in
                      Button(source.servingOptions[i].name) { selection.optionIndex = i }
                  }
              } label: {
                  HStack {
                      Text("Einheit: \(option.name)").font(.appHeadline).foregroundStyle(Color.textPrimary)
                      Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                          .foregroundStyle(Color.seaGlass)
                      Spacer()
                  }
                  .padding(.vertical, 8)
              }
          }
      }

      private var totalsRow: some View {
          let t = totals
          return VStack(spacing: 8) {
              Text("\(Int(t.kcal).formatted()) kcal")
                  .font(.appNumericLg).foregroundStyle(Color.textPrimary)
                  .contentTransition(.numericText()).animation(.easeInOut(duration: 0.2), value: t.kcal)
              HStack(spacing: 14) {
                  macroChip("P", value: t.protein, color: Macro.protein.pair.fg)
                  macroChip("KH", value: t.carbs, color: Macro.carbs.pair.fg)
                  macroChip("F", value: t.fat, color: Macro.fat.pair.fg)
              }
          }
          .frame(maxWidth: .infinity).padding(.top, 4)
      }

      @ViewBuilder
      private func macroChip(_ label: String, value: Double?, color: Color) -> some View {
          if let v = value {
              HStack(spacing: 4) {
                  Text(label).font(.appPill).tracking(0.4).foregroundStyle(color.opacity(0.85))
                  Text("\(Int(v))g").font(.appNumericSm).foregroundStyle(Color.textSecondary)
                      .contentTransition(.numericText()).animation(.easeInOut(duration: 0.2), value: v)
              }
          }
      }

      private func initialize() {
          guard !didInit else { return }
          didInit = true
          selection.optionIndex = min(max(selection.optionIndex, 0), max(source.servingOptions.count - 1, 0))
          if selection.quantity <= 0 { selection.quantity = 1 }
          quantityText = formatAmount(selection.quantity)
          // Auto-focus + select-all for immediate typing.
          DispatchQueue.main.async { quantityFocused = true }
      }

      private func isSelected(_ v: Double) -> Bool { abs(quantity - v) < 0.0001 }
      private func formatAmount(_ v: Double) -> String { v == floor(v) ? String(Int(v)) : String(format: "%g", v) }
      private func formatGrams(_ v: Double) -> String { v == floor(v) ? String(Int(v)) : String(format: "%.1f", v) }
      private func quickLabel(_ v: Double) -> String { isBaseUnit ? "\(Int(v)) \(source.baseUnit)" : formatAmount(v) + " ×" }
  }
  ```

  Note: the picker now binds `PortionSelection`, not `factor`. Call sites change in Stage 6.

- [ ] **Step 3: BUILD.** `PortionPickerCard` compiles standalone, but its call sites (`AddFoodSheet`, `EditLogEntrySheet`) still pass the old `factor:` binding → they will fail to compile. That's expected; fixed in Stage 6. Confirm the failures are ONLY those two call sites.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/PortionPickerCard.swift
  git commit -m "feat(portion): PortionPickerCard v3 — multi-unit selector + free entry + auto-focus + gram-equivalent"
  ```

---

# Stage 5 — Custom food create + edit

## Task 5.1: Rewrite `NewFoodItemView` (per-100 + serving editor)

**Files:** Modify `GabrielFuel/GabrielFuel/Views/Home/NewFoodItemView.swift`

- [ ] **Step 1: Read the current file** to preserve its sheet chrome / dismiss / save-callback wiring.

- [ ] **Step 2: Restructure state + form:**
  - Inputs: `name`, `baseUnit` ("g"/"ml" segmented), nutrition entered **per 100 \(baseUnit)** (`caloriesPer100Text`, `proteinPer100Text`, `carbsPer100Text`, `fatPer100Text`).
  - Serving editor: `@State private var servingOptions: [ServingOption] = []` (named servings beyond the base). A list with rows showing name + gram value; "+ Einheit" presents a preset menu (Portion / Stück / Glas / Tasse / EL / TL / Handvoll) then a gram TextField; rows swipe-deletable.
  - `defaultServingIndex` chosen via a checkmark (default: first named serving if any, else 0).
  - `isValid`: name non-empty, `Double(caloriesPer100Text) != nil`, every serving gramEquivalent > 0.
  - On save:
    ```swift
    let item = FoodItem(
        name: name,
        caloriesPer100: Double(caloriesPer100Text) ?? 0,
        baseUnit: baseUnit,
        proteinPer100: Double(proteinPer100Text),
        carbsPer100: Double(carbsPer100Text),
        fatPer100: Double(fatPer100Text),
        servingOptions: servingOptions,   // base unit auto-prepended by FoodItem.init
        defaultServingIndex: chosenDefaultIndex,
        source: .manual
    )
    modelContext.insert(item)
    ```
  (The `FoodItem.init` guarantees the base unit option exists at index 0, so `chosenDefaultIndex` must account for that offset — if the user marks the 1st named serving as default, that's index 1 in the final array. Compute accordingly: `chosenDefaultIndex = markedNamedServingPosition + 1`, or 0 for base.)

- [ ] **Step 3: BUILD.** NewFoodItemView compiles.

- [ ] **Step 4: Manual check** (simulator): create a food "Müsli", per-100 = 380 kcal, add serving "Portion" = 60g, save → appears in DB.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/NewFoodItemView.swift
  git commit -m "feat(food): NewFoodItemView per-100 input + serving-option editor"
  ```

## Task 5.2: Rewrite `FoodItemDetailView` edit form

**Files:** Modify `GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodItemDetailView.swift`

The current edit form binds `$item.servingSize` / `$item.caloriesPerServing` — now computed (no setter) → won't compile.

- [ ] **Step 1: Replace the edit form** to bind the per-100 stored properties directly: `$item.caloriesPer100`, `$item.proteinPer100`, `$item.carbsPer100`, `$item.fatPer100`, `$item.baseUnit`. Add the same serving-option editor as Task 5.1 (extract a shared `ServingOptionEditor` subview into `FoodItemDetailView.swift` or a small new file used by both — DRY). Keep the MacroPill summary row (reads `caloriesPer100`-derived per-serving or per-100; show per-100 macros).

- [ ] **Step 2: BUILD.** Compiles.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodItemDetailView.swift
  git commit -m "feat(food): FoodItemDetail edits per-100 base + serving options"
  ```

---

# Stage 6 — Log paths

## Task 6.1: Update `AddFoodSheet` picker binding + log build + validation

**Files:** Modify `GabrielFuel/GabrielFuel/Views/Home/AddFoodSheet.swift`

Two picker call sites (local FoodItem ~404, OFF product ~497). Each currently uses `@State var factor: Double` + `source.totals(factor:)`.

- [ ] **Step 1: Replace per call site:**
  - `@State private var selection = PortionSelection(optionIndex: 0, quantity: 1)`
  - On appear / when source resolves, seed `selection.optionIndex = source.defaultServingIndex`.
  - `PortionPickerCard(source: source, selection: $selection)`
  - Resolve at confirm:
    ```swift
    let opt = source.option(at: selection.optionIndex)
    let grams = opt.gramEquivalent * selection.quantity
    let t = source.totals(grams: grams)
    let entry = LogEntry(
        foodItem: <the FoodItem (local) or the just-imported FoodItem (OFF)>,
        foodName: source.displayName,
        mealType: mealType,
        servings: selection.quantity,
        servingLabel: opt.name,
        calories: t.kcal,
        protein: t.protein,
        carbs: t.carbs,
        fat: t.fat,
        date: date
    )
    ```
    (Match the existing `LogEntry` init argument order/labels — read the file.)
  - **Validation**: disable the "Hinzufügen" button when `selection.quantity <= 0`.
  - The display lines at ~285/~396 read `item.caloriesPerServing`/`servingSize`/`servingUnit` — these still work via computed accessors; leave them or switch to "100 \(baseUnit) = X kcal" for consistency (judgment).

- [ ] **Step 2: BUILD.** AddFoodSheet compiles.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/AddFoodSheet.swift
  git commit -m "feat(log): AddFoodSheet uses PortionSelection + records servingLabel + validates quantity"
  ```

## Task 6.2: Update `EditLogEntrySheet` picker binding

**Files:** Modify `GabrielFuel/GabrielFuel/Views/Home/EditLogEntrySheet.swift` (~46–56)

- [ ] **Step 1:** Replace the `PortionPickerCard(source:factor:)` usage with the `selection` binding. The current auto-recalc block (lines 53–56) reads `foodItem.caloriesPerServing * newServings` — replace with the grams-based resolve:
  ```swift
  let opt = source.option(at: selection.optionIndex)
  let t = source.totals(grams: opt.gramEquivalent * selection.quantity)
  calories = t.kcal; protein = t.protein; carbs = t.carbs; fat = t.fat
  ```
  On save, also write `entry.servingLabel = opt.name` and `entry.servings = selection.quantity`.
  Seed `selection` from the entry being edited: optionIndex from a matching servingLabel if present (else default), quantity from `entry.servings`.

- [ ] **Step 2: BUILD + TEST.** All call sites now compile; run full suite. The fresh-boot test (Task 1.4) + all conversion tests now pass. Expected: 94 + (Stage-2 tests) green, 0 failures.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/EditLogEntrySheet.swift
  git commit -m "feat(log): EditLogEntrySheet uses PortionSelection"
  ```

## Task 6.3: `LogEntryRow` shows the chosen unit

**Files:** Modify `GabrielFuel/GabrielFuel/Views/Home/MealSlotView.swift` (`LogEntryRow`)

- [ ] **Step 1:** Replace the portion subtitle:
  ```swift
  // Old: entry.servings == 1.0 ? "1 Portion" : String(format: "%.1f Portionen", entry.servings)
  Text(portionDescription(entry))
  // ...
  private func portionDescription(_ entry: LogEntry) -> String {
      let qty = entry.servings
      let qtyStr = qty == floor(qty) ? String(Int(qty)) : String(format: "%g", qty)
      return "\(qtyStr) \(entry.servingLabel ?? "Portion")"
  }
  ```
  (No pluralization — colloquial German, per spec §10.)

- [ ] **Step 2: BUILD.** Compiles.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/MealSlotView.swift
  git commit -m "feat(log): meal-slot rows show chosen serving unit (2 Stück, 73 g)"
  ```

---

# Stage 7 — DummyDataSeeder

## Task 7.1: Update seeder to the per-100 shape

**Files:** Modify `GabrielFuel/GabrielFuel/Helpers/DummyDataSeeder.swift`

- [ ] **Step 1:** The seeded foods currently use `kcal` as "per serving" with `servingSize`. Since the seed values are per-100-style (e.g. Hähnchenbrust 165 kcal, servingSize 100), reinterpret `kcal` as per-100 and add a named serving. Update `SeedFood` to:
  ```swift
  struct SeedFood {
      let name: String
      let kcalPer100: Double
      let p: Double; let c: Double; let f: Double   // per 100
      let baseUnit: String
      let serving: (name: String, grams: Double)?   // optional named serving
      let favorite: Bool
  }
  ```
  Convert the existing entries (the per-100 numbers are already correct for `servingSize: 100` rows; for non-100 rows like Haferflocken servingSize 40, the kcal 152 was per-40 → per-100 = 152/40×100 = 380). Be careful: rows where servingSize ≠ 100 had per-serving kcal, so per100 = kcal/servingSize×100. Apply that conversion when porting each row. Add sensible named servings (Haferflocken "Portion" 40g, Banane "Stück" 120g, Ei "Stück" 50g, etc.).

- [ ] **Step 2:** Build the FoodItem:
  ```swift
  var opts: [ServingOption] = []
  if let s = seed.serving { opts.append(ServingOption(name: s.name, gramEquivalent: s.grams)) }
  let item = FoodItem(
      name: seed.name, caloriesPer100: seed.kcalPer100, baseUnit: seed.baseUnit,
      proteinPer100: seed.p, carbsPer100: seed.c, fatPer100: seed.f,
      servingOptions: opts, defaultServingIndex: opts.isEmpty ? 0 : 1,
      isFavorite: seed.favorite, source: .manual
  )
  ```
  When seeding `LogEntry`s, set `servingLabel` to the chosen unit and `servings` to the quantity; compute `calories` via `item.totals(grams: optionGrams × qty)`.

- [ ] **Step 3: BUILD + TEST.** Full suite green.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Helpers/DummyDataSeeder.swift
  git commit -m "refactor(seed): dummy foods use per-100 base + serving options"
  ```

---

# Stage 8 — Smoke test

## Task 8.1: Rebuild, reinstall, verify multi-unit flow with screenshots

**Files:** none (verification)

- [ ] **Step 1:** Uninstall + rebuild + install on iPhone 17 Pro sim (UDID `0373D2C3-8C07-47BE-88F0-C171B4116EC4`, bundle `com.gabrielfuel.app`). The schema mismatch wipes the old store; the seeder repopulates in the new shape.

- [ ] **Step 2:** Screenshots to `~/Desktop/multiunit-screenshots/`:
  - Home meal slots showing varied units ("1 Stück", "40 g Portion", etc.)
  - Add-food → pick a food → PortionPickerCard v3: unit selector + free quantity field (auto-focused) + "= X g" line + live kcal
  - Type an exact amount (e.g. 73) → totals update
  - Switch unit (Portion → g) → quantity/grams behave correctly
  - Create custom food → serving editor with a preset + custom gram value

- [ ] **Step 3:** Confirm: free numeric entry works, gram-equivalent shows, validation disables add at 0, units display in log rows.

- [ ] **Step 4:** Report findings + screenshot paths. No commit unless a fix is needed.

---

## Self-Review

**1. Spec coverage:**
- §3.1 FoodItem per-100 → Task 1.2 ✓
- §3.2 ServingOption → Task 1.1 ✓
- §3.3 LogEntry.servingLabel → Task 1.3 ✓
- §4 schema (no migration, SchemaV1 baseline) → Task 1.4 ✓
- §5 conversion math → Task 1.2 (`totals`), Task 2.1 (PortionSource), tests Task 2.1 ✓
- §6 PortionSource rewrite → Task 2.1 ✓
- §7 PortionPickerCard v3 (unit menu, free entry, auto-focus, gram-equivalent, validation, chips) → Task 4.1 (UI) + Task 6.1 (validation at call site) ✓
- §8 OFF lossless import → Task 2.1 (PortionSource OFF init) + Task 3.1 (FoodDatabaseViewModel) ✓
- §9 custom food editor → Tasks 5.1 + 5.2 ✓
- §10 log paths + display → Tasks 6.1, 6.2, 6.3 ✓
- §11 DummyDataSeeder → Task 7.1 ✓
- §12 tests → Tasks 1.1, 1.4, 2.1 ✓ (no migration test, correct)
- §13 staging → 8 stages ✓

No gaps.

**2. Placeholder scan:** No "TBD"/"implement later". The `<the FoodItem …>` / `<chosenDefaultIndex>` markers in Tasks 5.1/6.1 are explicit "read the file and match" instructions with the surrounding logic specified — acceptable for sites whose exact local variable names must be read from the file. Each is accompanied by the concrete construction code.

**3. Type consistency:**
- `ServingOption(name:gramEquivalent:)` consistent across all tasks ✓
- `PortionSelection(optionIndex:quantity:)` consistent (Task 4.1 defines, Tasks 6.1/6.2 consume) ✓
- `PortionSource.totals(grams:)` + `.option(at:)` consistent (Task 2.1 defines, 4.1/6.1/6.2 consume) ✓
- `FoodItem.init(caloriesPer100:baseUnit:...servingOptions:defaultServingIndex:)` consistent (Task 1.2 defines, used in 3.1, 5.1, 7.1) ✓
- `FoodItem.totals(grams:)` (Task 1.2) and `PortionSource.totals(grams:)` (Task 2.1) intentionally parallel ✓
- `LogEntry(... servingLabel: ...)` consistent (Task 1.3 adds, 6.1/6.2/7.1 use) ✓

No inconsistencies.

---

## Execution Handoff

Plan complete and saved to `docs/superpowers/plans/2026-05-25-multi-unit-servings.md`. Two execution options:

**1. Subagent-Driven (recommended)** — fresh subagent per task, spec + code-quality review between tasks.

**2. Inline Execution** — execute in this session with checkpoints.
