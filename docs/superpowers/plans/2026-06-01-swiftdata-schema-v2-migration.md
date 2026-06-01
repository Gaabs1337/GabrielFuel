# SwiftData Explicit V1→V2 Migration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace SwiftData's implicit best-effort migration with an explicit, versioned migration plan so TestFlight/App Store schema upgrades are deterministic and the destructive wipe+retry fallback is essentially never hit.

**Architecture:** Freeze the current model shapes as a `SchemaV1` enum containing *nested* `@Model` snapshot classes (immutable record of the launch baseline — SwiftData derives the entity name from the simple class name, so `SchemaV1.FoodItem` persists as entity `"FoodItem"`, matching both the live `FoodItem` and any v1 store on disk). Add `SchemaV2` that references the *live* top-level model types, so V2 auto-tracks the current shape. Register a `.lightweight` `MigrationStage` V1→V2. Today V1≡V2 (no-op migration), but the moment any live model gains/loses a property, the V1→V2 diff becomes a real lightweight migration with zero additional plumbing — and the regression test proves a v1 store upgrades without data loss.

**Tech Stack:** Swift 5.9+, SwiftData (iOS 17 deployment target), XCTest. Xcode project uses classic explicit file references for the app target, so all code is added to already-registered files (`GabrielFuelApp.swift`, `AuditRegressionTests.swift`) — **no `project.pbxproj` edits**.

---

## Background

- `GabrielFuelApp.swift:4-25` carries a `TODO(v1.1)` and audit ref I-7 documenting why this was deferred.
- Current state: `SchemaV1` references the *live* model types (so its fingerprint silently drifts whenever a model changes — the root disease I-7 flags), `versionIdentifier = (1,0,0)`, `AppMigrationPlan.stages = []`, and `GabrielFuelApp.init` relies on wipe+retry for catastrophic mismatches.
- There are **no version tags** and no shipped App Store build. The `FoodItem` per-100 refactor (2026-05-25) landed unversioned *after* the `adaptiveBannerDismissedAt` add (2026-05-16) and is already declared the SchemaV1 baseline (dev stores sacrificial). So V1 is defined as the **current** shape; this task establishes the versioning machinery, it does not retroactively migrate pre-per-100 dev stores.
- The 8 models in `SchemaV1.models`: `FoodItem`, `LogEntry`, `WeightEntry`, `UserSettings`, `WeeklyCheckin`, `WaterEntry`, `Recipe`, `RecipeIngredient`. Value types reused (unchanged): `ServingOption`, `FoodSource`, `MealType`.

## File Structure

- **Modify** `GabrielFuel/GabrielFuel/GabrielFuelApp.swift`
  - Replace the live-type-referencing `enum SchemaV1` with a frozen snapshot enum (8 nested `@Model` classes).
  - Add `enum SchemaV2` referencing the live top-level types (this is the old `SchemaV1` body, renamed + version bumped to `(2,0,0)`).
  - Update `AppMigrationPlan` (`schemas` lists both; `stages` has the lightweight V1→V2 stage).
  - Update `GabrielFuelApp.init` to build `Schema(versionedSchema: SchemaV2.self)`.
  - Rewrite the doc-comment block (remove the resolved `TODO(v1.1)`; document the V1-frozen / V2-live structure + how to add V3).
- **Modify** `GabrielFuelTests/AuditRegressionTests.swift`
  - Update the two `Schema(versionedSchema: SchemaV1.self)` references (lines ~220, ~296) to `SchemaV2.self` so the recovery tests mirror the app's live schema.
  - Append a new `SchemaMigrationTests` XCTestCase class (the V1→V2 data-survival test).
- **Modify** `docs/superpowers/audit-2026-05-16.md`
  - Flip I-7 status from DEFERRED to RESOLVED with a one-line pointer.

**Verification baseline:** 115 tests, 1 skipped, 0 failures. Target after this work: **116 tests, 1 skipped, 0 failures** (one new migration test).

**Test command (full suite):**
```bash
xcodebuild test -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,id=01B94DB3-84EB-455E-96C6-5C7B82DB39AF'
```
**Test command (migration test only):**
```bash
xcodebuild test -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,id=01B94DB3-84EB-455E-96C6-5C7B82DB39AF' -only-testing:GabrielFuelTests/SchemaMigrationTests
```

> **TDD note:** This is integration-level infra (a migration plan), so the "test" is the V1→V2 data-survival test in Task 4. We implement the schema infra first (Task 1) because the **115-test regression suite is the primary safety gate** for a no-op migration — it must stay green and be runnable immediately after the infra lands (Task 3) — and the new migration test depends on the V1 snapshot types existing. Each task still follows implement → run → verify → commit.

---

### Task 1: Freeze SchemaV1 + add SchemaV2 + migration stage + app init

**Files:**
- Modify: `GabrielFuel/GabrielFuel/GabrielFuelApp.swift:1-45` (the comment block + `SchemaV1` + `AppMigrationPlan`)
- Modify: `GabrielFuel/GabrielFuel/GabrielFuelApp.swift:55` (the `init` schema line)

- [ ] **Step 1: Replace the doc comment + `SchemaV1` + `AppMigrationPlan` (lines 1-45).**

Replace everything from the top-of-file comment through the end of `enum AppMigrationPlan` (the current lines 1-45, ending at the closing brace of `AppMigrationPlan`) with the following. Leave `import SwiftUI` / `import SwiftData` at the very top intact (they are line 1-2 and must remain).

```swift
import SwiftUI
import SwiftData

// MARK: - Versioned schema & migration plan
//
// SwiftData migrations are explicit and versioned (audit fix I-7, resolved 2026-06-01).
//
// `SchemaV1` is the FROZEN launch baseline: each nested `@Model` class is an immutable
// snapshot of the v1 shape. Never edit these — they exist so `AppMigrationPlan` can describe
// the on-disk v1 store independently of the live model classes. SwiftData derives the entity
// name from the *simple* class name, so `SchemaV1.FoodItem` persists as entity "FoodItem",
// matching both the live `FoodItem` and any v1 store on disk.
//
// `SchemaV2` references the LIVE top-level model types, so it always tracks the current shape.
// Today V1 and V2 are shape-identical (the V1→V2 stage is a no-op), but the instant a live
// model gains/loses/renames a property, the V1→V2 diff becomes a real lightweight migration
// with no new plumbing — and `SchemaMigrationTests` proves a v1 store upgrades without loss.
//
// To evolve the schema (e.g. add a property to UserSettings):
//   1. Edit the live model class (the property add).
//   2. Freeze the *current* live shape as a new `SchemaV2`-style nested snapshot, rename the
//      existing live-referencing enum to `SchemaV3` and bump its version to (3,0,0).
//   3. Add `.lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self)` to `stages`
//      (or `.custom(...)` if the change needs data transformation).
//   4. Point `Schema(versionedSchema:)` at the new latest schema.
// The wipe+retry fallback in `GabrielFuelApp.init` then only fires for truly corrupt stores.

/// Frozen snapshot of the v1.0 launch model shapes. IMMUTABLE — see file header.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [
            FoodItem.self,
            LogEntry.self,
            WeightEntry.self,
            UserSettings.self,
            WeeklyCheckin.self,
            WaterEntry.self,
            Recipe.self,
            RecipeIngredient.self
        ]
    }

    @Model
    final class FoodItem {
        var id: UUID
        var name: String
        var caloriesPer100: Double
        var proteinPer100: Double?
        var carbsPer100: Double?
        var fatPer100: Double?
        var baseUnit: String
        var servingOptions: [ServingOption]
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
            name: String = "",
            caloriesPer100: Double = 0,
            proteinPer100: Double? = nil,
            carbsPer100: Double? = nil,
            fatPer100: Double? = nil,
            baseUnit: String = "g",
            servingOptions: [ServingOption] = [],
            defaultServingIndex: Int = 0,
            isFavorite: Bool = false,
            barcode: String? = nil,
            openFoodFactsId: String? = nil,
            imageURL: String? = nil,
            source: FoodSource = .manual,
            createdAt: Date = Date(),
            updatedAt: Date = Date()
        ) {
            self.id = id
            self.name = name
            self.caloriesPer100 = caloriesPer100
            self.proteinPer100 = proteinPer100
            self.carbsPer100 = carbsPer100
            self.fatPer100 = fatPer100
            self.baseUnit = baseUnit
            self.servingOptions = servingOptions
            self.defaultServingIndex = defaultServingIndex
            self.isFavorite = isFavorite
            self.barcode = barcode
            self.openFoodFactsId = openFoodFactsId
            self.imageURL = imageURL
            self.source = source
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    final class LogEntry {
        var id: UUID
        var foodItem: FoodItem?
        var foodName: String
        var servings: Double
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var mealType: MealType
        var servingLabel: String?
        var date: Date
        var createdAt: Date

        init(
            id: UUID = UUID(),
            foodItem: FoodItem? = nil,
            foodName: String = "",
            servings: Double = 1.0,
            calories: Double = 0,
            protein: Double? = nil,
            carbs: Double? = nil,
            fat: Double? = nil,
            mealType: MealType = .breakfast,
            servingLabel: String? = nil,
            date: Date = Date(),
            createdAt: Date = Date()
        ) {
            self.id = id
            self.foodItem = foodItem
            self.foodName = foodName
            self.servings = servings
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.mealType = mealType
            self.servingLabel = servingLabel
            self.date = date
            self.createdAt = createdAt
        }
    }

    @Model
    final class WeightEntry {
        var id: UUID
        var weight: Double
        var date: Date
        var note: String?

        init(id: UUID = UUID(), weight: Double = 0, date: Date = Date(), note: String? = nil) {
            self.id = id
            self.weight = weight
            self.date = date
            self.note = note
        }
    }

    @Model
    final class UserSettings {
        var id: UUID
        var dailyCalorieGoal: Double
        var proteinGoal: Double?
        var carbsGoal: Double?
        var fatGoal: Double?
        var useKilojoules: Bool
        var healthKitSyncEnabled: Bool
        var healthKitLastSync: Date?
        var adaptiveModeEnabled: Bool
        var sexRaw: String?
        var birthYear: Int?
        var heightCm: Double?
        var goalModeRaw: String?
        var weeklyRateKg: Double?
        var targetWeightKg: Double?
        var initialTDEE: Double?
        var tdeeSourceRaw: String?
        var tdeeLastRecalibratedAt: Date?
        var lastStaticGoal: Double?
        var hasSeenOnboarding: Bool = false
        var wantsLoggingReminder: Bool = false
        var loggingReminderHour: Int? = nil
        var wantsCheckinReminder: Bool = false
        var dailyWaterGoalMl: Int = 2000
        var adaptiveBannerDismissedAt: Date? = nil

        init(
            id: UUID = UUID(),
            dailyCalorieGoal: Double = 2000,
            proteinGoal: Double? = nil,
            carbsGoal: Double? = nil,
            fatGoal: Double? = nil,
            useKilojoules: Bool = false,
            healthKitSyncEnabled: Bool = false,
            healthKitLastSync: Date? = nil,
            adaptiveModeEnabled: Bool = false,
            sexRaw: String? = nil,
            birthYear: Int? = nil,
            heightCm: Double? = nil,
            goalModeRaw: String? = nil,
            weeklyRateKg: Double? = nil,
            targetWeightKg: Double? = nil,
            initialTDEE: Double? = nil,
            tdeeSourceRaw: String? = nil,
            tdeeLastRecalibratedAt: Date? = nil,
            lastStaticGoal: Double? = nil,
            hasSeenOnboarding: Bool = false,
            wantsLoggingReminder: Bool = false,
            loggingReminderHour: Int? = nil,
            wantsCheckinReminder: Bool = false,
            dailyWaterGoalMl: Int = 2000,
            adaptiveBannerDismissedAt: Date? = nil
        ) {
            self.id = id
            self.dailyCalorieGoal = dailyCalorieGoal
            self.proteinGoal = proteinGoal
            self.carbsGoal = carbsGoal
            self.fatGoal = fatGoal
            self.useKilojoules = useKilojoules
            self.healthKitSyncEnabled = healthKitSyncEnabled
            self.healthKitLastSync = healthKitLastSync
            self.adaptiveModeEnabled = adaptiveModeEnabled
            self.sexRaw = sexRaw
            self.birthYear = birthYear
            self.heightCm = heightCm
            self.goalModeRaw = goalModeRaw
            self.weeklyRateKg = weeklyRateKg
            self.targetWeightKg = targetWeightKg
            self.initialTDEE = initialTDEE
            self.tdeeSourceRaw = tdeeSourceRaw
            self.tdeeLastRecalibratedAt = tdeeLastRecalibratedAt
            self.lastStaticGoal = lastStaticGoal
            self.hasSeenOnboarding = hasSeenOnboarding
            self.wantsLoggingReminder = wantsLoggingReminder
            self.loggingReminderHour = loggingReminderHour
            self.wantsCheckinReminder = wantsCheckinReminder
            self.dailyWaterGoalMl = dailyWaterGoalMl
            self.adaptiveBannerDismissedAt = adaptiveBannerDismissedAt
        }
    }

    @Model
    final class WeeklyCheckin {
        var id: UUID
        var date: Date
        var statusRaw: String
        var oldTarget: Double
        var suggestedTarget: Double?
        var appliedTarget: Double?
        var reasonCodeRaw: String
        var trendWeight: Double?
        var trendChange14d: Double?
        var avgCaloriesLogged14d: Double?
        var tdeeEstimate: Double?
        var weighingsCount7d: Int
        var logDaysCount7d: Int
        var trendStddev7d: Double?
        var createdAt: Date

        init(
            id: UUID = UUID(),
            date: Date = Date(),
            statusRaw: String = "ignored",
            oldTarget: Double = 0,
            suggestedTarget: Double? = nil,
            appliedTarget: Double? = nil,
            reasonCodeRaw: String = "trendOnTrack",
            trendWeight: Double? = nil,
            trendChange14d: Double? = nil,
            avgCaloriesLogged14d: Double? = nil,
            tdeeEstimate: Double? = nil,
            weighingsCount7d: Int = 0,
            logDaysCount7d: Int = 0,
            trendStddev7d: Double? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.date = date
            self.statusRaw = statusRaw
            self.oldTarget = oldTarget
            self.suggestedTarget = suggestedTarget
            self.appliedTarget = appliedTarget
            self.reasonCodeRaw = reasonCodeRaw
            self.trendWeight = trendWeight
            self.trendChange14d = trendChange14d
            self.avgCaloriesLogged14d = avgCaloriesLogged14d
            self.tdeeEstimate = tdeeEstimate
            self.weighingsCount7d = weighingsCount7d
            self.logDaysCount7d = logDaysCount7d
            self.trendStddev7d = trendStddev7d
            self.createdAt = createdAt
        }
    }

    @Model
    final class WaterEntry {
        var id: UUID
        var amountMl: Int
        var date: Date
        var createdAt: Date

        init(id: UUID = UUID(), amountMl: Int = 0, date: Date = Date(), createdAt: Date = Date()) {
            self.id = id
            self.amountMl = amountMl
            self.date = date
            self.createdAt = createdAt
        }
    }

    @Model
    final class Recipe {
        var id: UUID
        var name: String
        var notes: String?
        var servingsYield: Double
        var isFavorite: Bool
        var totalCalories: Double
        var totalProtein: Double?
        var totalCarbs: Double?
        var totalFat: Double?
        @Relationship(deleteRule: .cascade, inverse: \RecipeIngredient.recipe)
        var ingredients: [RecipeIngredient] = []
        var createdAt: Date
        var lastUsedAt: Date?

        init(
            id: UUID = UUID(),
            name: String = "",
            notes: String? = nil,
            servingsYield: Double = 1,
            isFavorite: Bool = false,
            totalCalories: Double = 0,
            totalProtein: Double? = nil,
            totalCarbs: Double? = nil,
            totalFat: Double? = nil,
            createdAt: Date = Date(),
            lastUsedAt: Date? = nil
        ) {
            self.id = id
            self.name = name
            self.notes = notes
            self.servingsYield = servingsYield
            self.isFavorite = isFavorite
            self.totalCalories = totalCalories
            self.totalProtein = totalProtein
            self.totalCarbs = totalCarbs
            self.totalFat = totalFat
            self.createdAt = createdAt
            self.lastUsedAt = lastUsedAt
        }
    }

    @Model
    final class RecipeIngredient {
        var id: UUID
        var recipe: Recipe?
        var foodItem: FoodItem?
        var foodName: String
        var servings: Double
        var calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
        var createdAt: Date

        init(
            id: UUID = UUID(),
            foodItem: FoodItem? = nil,
            foodName: String = "",
            servings: Double = 1.0,
            calories: Double = 0,
            protein: Double? = nil,
            carbs: Double? = nil,
            fat: Double? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.foodItem = foodItem
            self.foodName = foodName
            self.servings = servings
            self.calories = calories
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
            self.createdAt = createdAt
        }
    }
}

/// Live schema — references the current top-level model classes, so it always tracks the
/// in-code shape. This is the launch shape today (V1≡V2); future edits land here via a new
/// version + stage (see file header).
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [
            FoodItem.self,
            LogEntry.self,
            WeightEntry.self,
            UserSettings.self,
            WeeklyCheckin.self,
            WaterEntry.self,
            Recipe.self,
            RecipeIngredient.self
        ]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
        ]
    }
}
```

- [ ] **Step 2: Point the container at the latest schema.**

In `GabrielFuelApp.init` change the schema line (currently `GabrielFuelApp.swift:55`):

```swift
        let schema = Schema(versionedSchema: SchemaV1.self)
```
to:
```swift
        let schema = Schema(versionedSchema: SchemaV2.self)
```

- [ ] **Step 3: Build the app target to confirm it compiles.**

Run:
```bash
xcodebuild build -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,id=01B94DB3-84EB-455E-96C6-5C7B82DB39AF' 2>&1 | tail -20
```
Expected: `** BUILD SUCCEEDED **`.

If you see "ambiguous use" / "invalid redeclaration" for a model name: confirm the snapshot classes are *nested inside* `enum SchemaV1` (not top-level) — nesting is what keeps `SchemaV1.FoodItem` distinct from the live top-level `FoodItem` while sharing the entity name.

### Task 2: Commit the schema infra

- [ ] **Step 1: Stage and commit.**

```bash
git add GabrielFuel/GabrielFuel/GabrielFuelApp.swift
git commit -m "$(cat <<'EOF'
feat(storage): freeze SchemaV1 + add SchemaV2 lightweight migration

Resolves I-7 / TODO(v1.1): SchemaV1 is now a frozen snapshot of the launch
shapes (nested @Model classes), SchemaV2 references the live model types, and
AppMigrationPlan declares an explicit lightweight V1→V2 stage. Future schema
changes ship with explicit migration intent instead of the implicit best-effort
path, so the wipe+retry fallback only fires for truly corrupt stores.

Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
EOF
)"
```

### Task 3: Regression gate — existing suite stays green

**Files:** none (verification only).

- [ ] **Step 1: Run the full existing suite.**

Run:
```bash
xcodebuild test -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,id=01B94DB3-84EB-455E-96C6-5C7B82DB39AF' 2>&1 | tail -30
```
Expected: `** TEST SUCCEEDED **`, **115 tests, 1 skipped, 0 failures** (baseline preserved — the no-op V1→V2 migration must not change any existing behavior). The `SwiftDataStoreRecoveryTests` in particular must still pass.

If `SwiftDataStoreRecoveryTests` now fails because it builds a container from `Schema(versionedSchema: SchemaV1.self)` while the plan targets V2, that is expected and fixed in Task 5 — but the rest of the suite must be green. (If you prefer, do Task 5 before re-running.)

### Task 4: Migration data-survival test

**Files:**
- Modify: `GabrielFuelTests/AuditRegressionTests.swift` (append a new class at end of file)

- [ ] **Step 1: Append the `SchemaMigrationTests` class to `AuditRegressionTests.swift`.**

Add to the very end of the file:

```swift

/// Proves the explicit V1→V2 SwiftData migration upgrades an on-disk v1 store without data
/// loss — i.e. a normal versioned upgrade does NOT trip the wipe+retry fallback in
/// `GabrielFuelApp.init`. `SchemaV1` is the frozen launch baseline; `AppMigrationPlan` bridges
/// it to the live `SchemaV2` shape via a lightweight stage. As `SchemaV2` evolves, this test
/// keeps verifying a true-v1 store still migrates cleanly.
final class SchemaMigrationTests: XCTestCase {

    func test_v1Store_migratesToV2_withoutDataLoss() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("migration.store")

        let foodID = UUID()
        let logID = UUID()
        let recipeID = UUID()
        let ingredientID = UUID()
        let day = Calendar.current.startOfDay(for: Date())

        // 1) Write a pure V1 store (stamped at SchemaV1's version — no migration plan).
        do {
            let v1Schema = Schema(versionedSchema: SchemaV1.self)
            let config = ModelConfiguration(schema: v1Schema, url: storeURL)
            let container = try ModelContainer(for: v1Schema, configurations: [config])
            let ctx = ModelContext(container)

            let food = SchemaV1.FoodItem(
                id: foodID,
                name: "Hähnchenbrust",
                caloriesPer100: 165,
                proteinPer100: 31,
                baseUnit: "g",
                servingOptions: [
                    ServingOption(name: "g", gramEquivalent: 1),
                    ServingOption(name: "Portion", gramEquivalent: 150)
                ],
                defaultServingIndex: 1,
                source: .manual
            )
            ctx.insert(food)

            let log = SchemaV1.LogEntry(
                id: logID, foodItem: food, foodName: "Hähnchenbrust",
                servings: 1.5, calories: 247.5, protein: 46.5,
                mealType: .lunch, servingLabel: "Portion", date: day
            )
            ctx.insert(log)

            let settings = SchemaV1.UserSettings(dailyCalorieGoal: 2200, adaptiveModeEnabled: true)
            settings.dailyWaterGoalMl = 2500
            settings.adaptiveBannerDismissedAt = day
            ctx.insert(settings)

            ctx.insert(SchemaV1.WeightEntry(weight: 82.4, date: day, note: "Morgens"))
            ctx.insert(SchemaV1.WaterEntry(amountMl: 500, date: day))
            ctx.insert(SchemaV1.WeeklyCheckin(
                date: day, statusRaw: "applied", oldTarget: 2000,
                suggestedTarget: 2100, reasonCodeRaw: "trendLag",
                weighingsCount7d: 5, logDaysCount7d: 7
            ))

            let recipe = SchemaV1.Recipe(id: recipeID, name: "Protein Bowl", servingsYield: 2, totalCalories: 600)
            let ingredient = SchemaV1.RecipeIngredient(
                id: ingredientID, foodItem: food, foodName: "Hähnchenbrust",
                servings: 2, calories: 330, protein: 62
            )
            ingredient.recipe = recipe
            recipe.ingredients = [ingredient]
            ctx.insert(recipe)

            try ctx.save()
        } // container released → store file unlocked for reopen

        // 2) Reopen the SAME store through the migration plan, targeting the live V2 shape.
        let v2Schema = Schema(versionedSchema: SchemaV2.self)
        let v2Config = ModelConfiguration(schema: v2Schema, url: storeURL)
        let migrated = try ModelContainer(
            for: v2Schema, migrationPlan: AppMigrationPlan.self, configurations: [v2Config]
        )
        let ctx = ModelContext(migrated)

        // 3) Every row survived, keyed by the live (top-level) model types.
        let foods = try ctx.fetch(FetchDescriptor<FoodItem>())
        XCTAssertEqual(foods.count, 1, "FoodItem must survive migration")
        let migratedFood = try XCTUnwrap(foods.first)
        XCTAssertEqual(migratedFood.id, foodID)
        XCTAssertEqual(migratedFood.name, "Hähnchenbrust")
        XCTAssertEqual(migratedFood.caloriesPer100, 165)
        XCTAssertEqual(migratedFood.proteinPer100, 31)
        XCTAssertEqual(migratedFood.servingOptions.count, 2)
        XCTAssertEqual(migratedFood.defaultServingIndex, 1)

        let logs = try ctx.fetch(FetchDescriptor<LogEntry>())
        XCTAssertEqual(logs.count, 1)
        let migratedLog = try XCTUnwrap(logs.first)
        XCTAssertEqual(migratedLog.id, logID)
        XCTAssertEqual(migratedLog.servingLabel, "Portion")
        XCTAssertEqual(migratedLog.foodItem?.id, foodID, "to-one relationship must survive")

        let settingsRows = try ctx.fetch(FetchDescriptor<UserSettings>())
        XCTAssertEqual(settingsRows.count, 1)
        let migratedSettings = try XCTUnwrap(settingsRows.first)
        XCTAssertEqual(migratedSettings.dailyCalorieGoal, 2200)
        XCTAssertTrue(migratedSettings.adaptiveModeEnabled)
        XCTAssertEqual(migratedSettings.dailyWaterGoalMl, 2500)
        XCTAssertEqual(migratedSettings.adaptiveBannerDismissedAt, day)

        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WeightEntry>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WaterEntry>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WeeklyCheckin>()).count, 1)

        let recipes = try ctx.fetch(FetchDescriptor<Recipe>())
        XCTAssertEqual(recipes.count, 1)
        let migratedRecipe = try XCTUnwrap(recipes.first)
        XCTAssertEqual(migratedRecipe.id, recipeID)
        XCTAssertEqual(migratedRecipe.ingredients.count, 1, "cascade relationship must survive")
        XCTAssertEqual(migratedRecipe.ingredients.first?.id, ingredientID)

        let ingredients = try ctx.fetch(FetchDescriptor<RecipeIngredient>())
        XCTAssertEqual(ingredients.count, 1)
        XCTAssertEqual(ingredients.first?.recipe?.id, recipeID, "inverse relationship must survive")
    }
}
```

- [ ] **Step 2: Run the migration test.**

Run:
```bash
xcodebuild test -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,id=01B94DB3-84EB-455E-96C6-5C7B82DB39AF' -only-testing:GabrielFuelTests/SchemaMigrationTests 2>&1 | tail -20
```
Expected: `** TEST SUCCEEDED **`, 1 test passed.

If it fails with a SwiftData error about the migration stage (e.g. lightweight stage rejected for identical schemas): the no-op lightweight stage is the suspect. Fallback — replace the stage with an explicit custom no-op:
```swift
        .custom(
            fromVersion: SchemaV1.self,
            toVersion: SchemaV2.self,
            willMigrate: nil,
            didMigrate: nil
        )
```
Re-run; this is functionally equivalent and avoids any lightweight-diff edge case. (Prefer `.lightweight` if it passes — it is the documented path and the task spec calls for it.)

- [ ] **Step 3: Commit the migration test.**

```bash
git add GabrielFuelTests/AuditRegressionTests.swift
git commit -m "$(cat <<'EOF'
test(storage): V1→V2 migration preserves all rows + relationships

Seeds an on-disk store with the frozen SchemaV1 shapes (all 8 models, incl.
to-one and cascade relationships), reopens it through AppMigrationPlan targeting
the live SchemaV2, and asserts every row and relationship survives — a
regression guard against a future schema change silently tripping wipe+retry.

Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
EOF
)"
```

### Task 5: Align recovery tests + audit doc with the live schema

**Files:**
- Modify: `GabrielFuelTests/AuditRegressionTests.swift` (lines ~220 and ~296)
- Modify: `docs/superpowers/audit-2026-05-16.md` (I-7 status)

- [ ] **Step 1: Update the two recovery-test schema references.**

In `SwiftDataStoreRecoveryTests`, change BOTH occurrences of:
```swift
        let schema = Schema(versionedSchema: SchemaV1.self)
```
to:
```swift
        let schema = Schema(versionedSchema: SchemaV2.self)
```
(One is in `test_defaultStore_resolvesIntoAppGroupContainer` ~line 220, one in `test_wipeRetry_recoversFromCorruptStore` ~line 296. These tests should mirror the app, which now opens V2. The store URL and corrupt-store behavior are unchanged by the version.) Use `replace_all` only if both lines are byte-identical; otherwise edit each with surrounding context.

- [ ] **Step 2: Flip audit I-7 status to RESOLVED.**

In `docs/superpowers/audit-2026-05-16.md`, find the line beginning:
```
**Status (Batch 3 — 2026-05-16): DEFERRED.**
```
(the paragraph under "### I-7"). Replace that status sentence's leading marker with:
```
**Status (2026-06-01): RESOLVED.** Implemented option (b): `SchemaV1` is now a frozen snapshot of the launch shapes, `SchemaV2` references the live model types, and `AppMigrationPlan` declares a lightweight V1→V2 stage. `SchemaMigrationTests` proves a v1 store upgrades without data loss. See `docs/superpowers/plans/2026-06-01-swiftdata-schema-v2-migration.md`.
```
Leave the rest of the I-7 paragraph (Location/Issue/Impact/Fix sketch) intact for historical context.

- [ ] **Step 3: Run the full suite.**

Run:
```bash
xcodebuild test -project GabrielFuel/GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,id=01B94DB3-84EB-455E-96C6-5C7B82DB39AF' 2>&1 | tail -30
```
Expected: `** TEST SUCCEEDED **`, **116 tests, 1 skipped, 0 failures**.

- [ ] **Step 4: Commit.**

```bash
git add GabrielFuelTests/AuditRegressionTests.swift docs/superpowers/audit-2026-05-16.md
git commit -m "$(cat <<'EOF'
test(storage): point recovery tests at live SchemaV2 + close audit I-7

Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
EOF
)"
```

### Task 6: Final verification

- [ ] **Step 1: Confirm the full suite and the exact counts.**

Run the full test command and confirm `** TEST SUCCEEDED **` with **116 tests, 1 skipped, 0 failures**. Capture the summary line for the completion report.

- [ ] **Step 2: Confirm git state is clean and on the feature branch.**

```bash
git status && git log --oneline -4
```
Expected: clean working tree, branch `feat/swiftdata-schema-v2-migration`, 3 new commits on top of `20cb1f7`.

---

## Self-Review

**1. Spec coverage:**
- (1) Freeze current shapes as SchemaV1 snapshot for all 8 types → Task 1, Step 1 (8 nested `@Model` classes). ✓
- (2) Add SchemaV2 with current property set → Task 1, Step 1 (`enum SchemaV2` referencing live types). ✓
- (3) Register `.lightweight` V1→V2 stage → Task 1, Step 1 (`AppMigrationPlan.stages`). ✓
- (4) Point `Schema(versionedSchema:)` at latest → Task 1, Step 2 (`SchemaV2.self`). ✓
- Migration test that loads a V1 store and confirms data survives → Task 4. ✓
- Verify with the given xcodebuild command, baseline 115→116 → Tasks 3, 5, 6. ✓
- Own branch → `feat/swiftdata-schema-v2-migration` (created). ✓

**2. Placeholder scan:** No TBD/TODO/"handle edge cases"/"similar to". All code blocks are complete and copy-pasteable. The only deferred decision is the documented `.lightweight`→`.custom` fallback in Task 4 Step 2, which includes the exact replacement code. ✓

**3. Type consistency:** Snapshot stored properties match the live models read from source (FoodItem 16 stored props incl. `servingOptions: [ServingOption]`; UserSettings 25 stored props incl. `adaptiveBannerDismissedAt`; Recipe cascade `@Relationship(... inverse: \RecipeIngredient.recipe)`; etc.). Value types (`ServingOption`, `FoodSource`, `MealType`) are reused, not re-snapshotted (their shape is unchanged). The migration test references `SchemaV1.*` nested types (created in Task 1) and the live top-level types for assertions — both exist. `AppMigrationPlan`, `SchemaV1`, `SchemaV2` names are consistent across app + tests. ✓

## Risks & Notes

- **No-op lightweight stage:** Today V1≡V2, so the stage performs no field changes. If SwiftData rejects a same-shape lightweight stage at runtime, Task 4 Step 2 has the `.custom(...)` fallback. The migration test is the empirical gate.
- **Entity-name aliasing:** Relies on SwiftData deriving the entity name from the simple class name (so `SchemaV1.FoodItem` ≡ entity `"FoodItem"`). This is the Apple-documented versioned-migration pattern (WWDC23 "Model your schema with SwiftData"). The migration test fails loudly if this assumption breaks (rows would not be found post-migration).
- **Scope:** Pre-per-100 / pre-versioned dev stores remain sacrificial (wipe+retry), consistent with the existing `GabrielFuelApp.swift` baseline comment and README "Bekannte Limits". This task makes *future* upgrades deterministic; it does not resurrect old dev stores.
