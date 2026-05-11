# Design-System Port Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Port GabrielLift's premium design system to GabrielFuel — Sea Glass Teal as brand, two-track palette (Meal chrome + Macro data-viz), 9 staged commits replacing every default-iOS chrome with bespoke components, without changing any feature behavior.

**Architecture:** Foundation-first staging. Stage 0 imports + adapts `DesignSystem/` tokens & components. Stages 1–4 reskin tabs sequentially (Home, Stats, Food DB, Settings+Onboarding). Stage 5 sweeps for sheet/picker/searchable anti-patterns. Stage 6 swaps default `TabView` for custom action-centred bar. Stage 7 upgrades flagship adaptive-mode surfaces. Stages 8–9 ship icon and final audit.

**Tech Stack:** Swift 5.9+, SwiftUI, SwiftData, iOS 17+. No new dependencies. No new test infrastructure (existing 52 unit tests stay green).

**Spec:** [`docs/superpowers/specs/2026-05-10-design-system-port-design.md`](../specs/2026-05-10-design-system-port-design.md)

**Source design system:** `/Users/gabs/GabrielLift/GabrielLift/DesignSystem/` (read-only reference; we adapt files into our tree)

---

## Conventions used in this plan

- **Build verification command** (used at end of nearly every task — abbreviated `BUILD` below):
  ```bash
  xcodebuild -project GabrielFuel/GabrielFuel.xcodeproj \
    -scheme GabrielFuel \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    build 2>&1 | tail -5
  ```
  Expected: `** BUILD SUCCEEDED **`
- **Test command** (after logic-bearing changes — abbreviated `TEST` below):
  ```bash
  xcodebuild test -project GabrielFuel/GabrielFuel.xcodeproj \
    -scheme GabrielFuel \
    -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -10
  ```
  Expected: 52 tests pass (1 skipped — pre-existing EWMA fixture issue; not affected by this work)
- All `Pair(bg, fg)` types come from the ported `ExercisePalette.swift` (renamed conceptually but the `Pair` struct definition is reused — see Stage 0 Task 6).
- All hex anchors are calibrated against AA contrast in Stage 0 Task 2; downstream tasks use the tokens, never inline hex.
- Commit messages follow existing project style: `feat:`, `docs:`, `refactor:`, `chore:` prefixes; imperative; brief.

---

## File structure

### New files
```
GabrielFuel/GabrielFuel/DesignSystem/
├── AppTheme.swift              # Tokens (colors, fonts, .premiumCard()), rebrand amber→seaGlass
├── ConfirmSheet.swift          # 1:1 port from GabrielLift
├── SelectionSheet.swift        # 1:1 port
├── SearchField.swift           # 1:1 port
├── EmptyStateView.swift        # 1:1 port
├── MealPalette.swift           # NEW — extends MealType with Pair(bg, fg)
├── MacroPalette.swift          # NEW — Macro enum with Pair(bg, fg)
├── MealPill.swift              # NEW — capsule chip for meals
├── MacroPill.swift             # NEW — capsule chip for macros
└── FoodThumbnail.swift         # NEW — adapted from ExerciseThumbnail

GabrielFuel/GabrielFuel/Views/Home/
├── CalorieRingHero.swift       # NEW — small iconic ring
├── MacroStatStrip.swift        # NEW — 3-cell stat strip
├── ForecastCardV2.swift        # NEW — replaces ForecastCard.swift
└── WeeklyCheckinCardV2.swift   # NEW — replaces WeeklyCheckinCard.swift

GabrielFuel/GabrielFuel/Views/Components/
├── CustomTabBar.swift          # NEW — action-centred tab bar
└── AddFoodActionSheet.swift    # NEW — bottom-sheet for 4 logging paths
```

### Modified files (touched in stages 1–9)
- `ContentView.swift` — TabView → CustomTabBar (Stage 6)
- `Views/Home/HomeView.swift` — hero header, ring+strip hybrid (Stage 1)
- `Views/Home/MealSlotView.swift` — MealPalette tints, drop inline hex (Stage 1)
- `Views/Home/DaySummaryHeader.swift` — replaced/restructured around CalorieRingHero (Stage 1)
- `Views/Home/MacroBarView.swift` — MacroPalette colors (Stage 1)
- `Views/Home/WaterCard.swift`, `TargetReachedCard.swift` — token use (Stage 1)
- `Views/Home/AddFoodSheet.swift`, `EditLogEntrySheet.swift`, `EditTargetSheet.swift`, `AddWaterSheet.swift`, `NewFoodItemView.swift` — SearchField, ConfirmSheet, MacroPalette (Stages 1, 5)
- `Views/Stats/StatsView.swift`, `CalorieChartView.swift`, `MacroTrendView.swift`, `AddWeightSheet.swift`, `AllAdjustmentsView.swift`, `TimeRangePicker.swift` — chart palette, hero header (Stages 2, 7)
- `Views/Stats/InsightsView.swift` — drop inline hex (Stage 2)
- `Views/FoodDatabase/FoodDatabaseView.swift`, `FoodItemDetailView.swift`, `RecipeBuilderView.swift`, `RecipeListView.swift`, `LogRecipeSheet.swift` — hero header, SearchField, MacroPalette (Stage 3)
- `Views/Settings/SettingsView.swift`, `CalorieGoalDetailSheet.swift`, `NotificationSettingsView.swift`, `AdaptiveModeIntroSheet.swift`, `AdaptiveOnboardingTier1View.swift`, `AdaptiveOnboardingTier2View.swift` — token use, Letter-Tile icons (Stage 4)
- `Views/Onboarding/OnboardingFlow.swift` — visual update, soft-permission check (Stage 4)
- `Assets.xcassets/AppIcon.appiconset/AppIcon.png` — replace placeholder (Stage 8)

### Files deleted
- `Views/Home/ForecastCard.swift` (replaced by V2 in Stage 7)
- `Views/Home/WeeklyCheckinCard.swift` (replaced by V2 in Stage 7)

---

# Stage 0 — Foundation

Token files and core component ports. Compiles & tests green at end. No view yet uses the new design.

## Task 0.1: Create the DesignSystem folder structure

**Files:**
- Create: `GabrielFuel/GabrielFuel/DesignSystem/.gitkeep` (placeholder so the folder exists in git)

- [ ] **Step 1: Create directory**
  ```bash
  mkdir -p GabrielFuel/GabrielFuel/DesignSystem
  touch GabrielFuel/GabrielFuel/DesignSystem/.gitkeep
  ```
- [ ] **Step 2: Verify**
  ```bash
  ls GabrielFuel/GabrielFuel/DesignSystem/
  ```
  Expected: `.gitkeep`
- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/DesignSystem/.gitkeep
  git commit -m "chore: add DesignSystem folder for design-token files"
  ```

---

## Task 0.2: Port AppTheme.swift with brand rebrand

The source `AppTheme.swift` from GabrielLift defines color tokens (including `Color.amber` / `Color.amberDim`), `Color(hex:)` initializer, the 8 font tokens, and the `.premiumCard()` view modifier. We port it verbatim except for the brand color rebrand: `amber` → `seaGlass`, with the Sea Glass Teal hex anchors.

**Files:**
- Read: `/Users/gabs/GabrielLift/GabrielLift/DesignSystem/AppTheme.swift`
- Create: `GabrielFuel/GabrielFuel/DesignSystem/AppTheme.swift`

- [ ] **Step 1: Read the source**
  ```bash
  cat /Users/gabs/GabrielLift/GabrielLift/DesignSystem/AppTheme.swift
  ```
  Expected: ~150 lines defining Color extensions (bgPrimary, bgSecondary, bgTertiary, themeBorder, textPrimary/Secondary/Tertiary, amber, amberDim, warmupTint, healthKitRed), Font extensions (appHero through appCaption), the `Color(hex:)` initializer, and a `premiumCard` ViewModifier with its `.premiumCard()` extension method.

- [ ] **Step 2: Copy file to GabrielFuel and rebrand**

  Copy the file to the new location, then apply these substitutions:

  | Old | New |
  |---|---|
  | `Color.amber` | `Color.seaGlass` |
  | `Color.amberDim` | `Color.seaGlassDim` |
  | `static let amber = Color(...)` (light/dark hex pair) | `static let seaGlass = Color.adaptive(light: "0E9F8A", dark: "3FCBAE")` |
  | `static let amberDim` (12% amber) | `static let seaGlassDim = seaGlass.opacity(0.12)` |
  | `warmupTint` | keep as-is — used only by GabrielLift workout context; harmless to leave defined. Alternatively delete since unused — if so, also remove its color hex. **Recommendation: delete** (YAGNI) |

  Add a new token next to `healthKitRed`:
  ```swift
  static let warningRed = Color.adaptive(light: "E04B5C", dark: "F26B7A")
  ```

  (`Color.adaptive(light:dark:)` is a helper that already exists in the source file — preserve it exactly. If the source uses a different idiom for adaptive colors, mirror that idiom; do not invent a new one.)

  Keep `healthKitRed` exactly as-is (`#FB2D54`) per spec §3.2.

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`. If a token is referenced from somewhere in GabrielFuel that doesn't exist yet (it shouldn't be — nothing else has imported AppTheme yet), the error will name the file/line.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/DesignSystem/AppTheme.swift
  git commit -m "feat: add DesignSystem/AppTheme with seaGlass brand tokens"
  ```

---

## Task 0.3: Port the four core components 1:1

`ConfirmSheet`, `SelectionSheet`, `SearchField`, `EmptyStateView` are direct copies — they reference `Color.amber` etc. through `AppTheme` tokens, and after the rebrand of Task 0.2 they automatically pick up `Color.seaGlass`. No adaptation needed beyond updating the symbol names.

**Files:**
- Read: `/Users/gabs/GabrielLift/GabrielLift/DesignSystem/ConfirmSheet.swift`, `SelectionSheet.swift`, `SearchField.swift`, `EmptyStateView.swift`
- Create: `GabrielFuel/GabrielFuel/DesignSystem/ConfirmSheet.swift`, `SelectionSheet.swift`, `SearchField.swift`, `EmptyStateView.swift`

- [ ] **Step 1: Copy each file**
  ```bash
  cp /Users/gabs/GabrielLift/GabrielLift/DesignSystem/ConfirmSheet.swift GabrielFuel/GabrielFuel/DesignSystem/
  cp /Users/gabs/GabrielLift/GabrielLift/DesignSystem/SelectionSheet.swift GabrielFuel/GabrielFuel/DesignSystem/
  cp /Users/gabs/GabrielLift/GabrielLift/DesignSystem/SearchField.swift GabrielFuel/GabrielFuel/DesignSystem/
  cp /Users/gabs/GabrielLift/GabrielLift/DesignSystem/EmptyStateView.swift GabrielFuel/GabrielFuel/DesignSystem/
  ```

- [ ] **Step 2: Rename `Color.amber` → `Color.seaGlass` everywhere in the four files**

  Use a single sed pass:
  ```bash
  cd GabrielFuel/GabrielFuel/DesignSystem
  for f in ConfirmSheet.swift SelectionSheet.swift SearchField.swift EmptyStateView.swift; do
    sed -i '' 's/Color\.amber\b/Color.seaGlass/g' "$f"
    sed -i '' 's/\.amber\b/.seaGlass/g' "$f"
  done
  cd -
  ```
  Then visually inspect each file — search for any remaining `amber` references and rename to `seaGlass` (the second sed catches `.amber` in shorthand contexts, but if a comment mentions amber, leave it as-is or update it for clarity).

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/DesignSystem/ConfirmSheet.swift \
          GabrielFuel/GabrielFuel/DesignSystem/SelectionSheet.swift \
          GabrielFuel/GabrielFuel/DesignSystem/SearchField.swift \
          GabrielFuel/GabrielFuel/DesignSystem/EmptyStateView.swift
  git commit -m "feat: port ConfirmSheet, SelectionSheet, SearchField, EmptyStateView from GabrielLift"
  ```

---

## Task 0.4: Port ExercisePalette → split into MealPalette + MacroPalette

GabrielLift's `ExercisePalette.swift` defines a `Pair(bg: Color, fg: Color)` struct and a `MuscleGroup` extension that returns a pair per muscle case. We re-use the `Pair` struct (place it in `MealPalette.swift` as the canonical home), then add Macro/Meal extensions.

**Files:**
- Read: `/Users/gabs/GabrielLift/GabrielLift/DesignSystem/ExercisePalette.swift`
- Create: `GabrielFuel/GabrielFuel/DesignSystem/MealPalette.swift`
- Create: `GabrielFuel/GabrielFuel/DesignSystem/MacroPalette.swift`

- [ ] **Step 1: Read source for Pair shape**

  ```bash
  cat /Users/gabs/GabrielLift/GabrielLift/DesignSystem/ExercisePalette.swift
  ```
  Note the `Pair` struct definition (likely `struct Pair { let bg: Color; let fg: Color }`) and the `Color.adaptive(light:dark:)` usage pattern.

- [ ] **Step 2: Create `MealPalette.swift`**

  ```swift
  import SwiftUI

  /// A foreground / background pair tuned for legibility against `bgPrimary` in both color schemes.
  struct Pair {
      let bg: Color
      let fg: Color
  }

  /// Atmospheric tones evoking time-of-day. Used in `MealSlotView` background tint,
  /// `MealPill`, day-segment breakdowns. Intentionally avoids the brand-Teal family
  /// and the warning-Red family.
  extension MealType {
      var pair: Pair {
          switch self {
          case .breakfast:
              return Pair(
                  bg: .adaptive(light: "E08A6F", dark: "EFA38A"),
                  fg: .adaptive(light: "8C4A33", dark: "F2C2B1")
              )
          case .lunch:
              return Pair(
                  bg: .adaptive(light: "B89968", dark: "D1B583"),
                  fg: .adaptive(light: "6B563A", dark: "EFE0C2")
              )
          case .dinner:
              return Pair(
                  bg: .adaptive(light: "5E6A8E", dark: "8090B0"),
                  fg: .adaptive(light: "37425E", dark: "D5DCEA")
              )
          case .snack:
              return Pair(
                  bg: .adaptive(light: "7B8048", dark: "9DA565"),
                  fg: .adaptive(light: "474B26", dark: "DFE3C2")
              )
          }
      }
  }
  ```

- [ ] **Step 3: Create `MacroPalette.swift`**

  ```swift
  import SwiftUI

  /// Three macros that travel everywhere macro data surfaces. Used in `MacroStatStrip`,
  /// `MacroBarView`, Macro-Trend chart lines, edit-sheet field accents, food-detail chips.
  /// Avoids brand-Teal, warning-Red, and Meal-Palette hue ranges.
  enum Macro: String, CaseIterable {
      case protein
      case carbs
      case fat

      var label: String {
          switch self {
          case .protein: return "Protein"
          case .carbs:   return "Carbs"
          case .fat:     return "Fett"
          }
      }

      var pair: Pair {
          switch self {
          case .protein:
              return Pair(
                  bg: .adaptive(light: "8B3A4F", dark: "B85F75"),
                  fg: .adaptive(light: "551E2E", dark: "EFC9D2")
              )
          case .carbs:
              return Pair(
                  bg: .adaptive(light: "C29032", dark: "DBAA52"),
                  fg: .adaptive(light: "705017", dark: "F4DFB6")
              )
          case .fat:
              return Pair(
                  bg: .adaptive(light: "6B3F6E", dark: "9367A0"),
                  fg: .adaptive(light: "3D2440", dark: "D9C5DD")
              )
          }
      }
  }
  ```

- [ ] **Step 4: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`. If `Color.adaptive` errors, the helper is defined under a different name in `AppTheme.swift` — match that idiom.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/DesignSystem/MealPalette.swift \
          GabrielFuel/GabrielFuel/DesignSystem/MacroPalette.swift
  git commit -m "feat: add MealPalette + MacroPalette with two-track tonal pairs"
  ```

---

## Task 0.5: Port MusclePill → MealPill + MacroPill

GabrielLift's `MusclePill.swift` is a capsule chip pulling its colors from `ExercisePalette`. Split into two GabrielFuel-native components.

**Files:**
- Read: `/Users/gabs/GabrielLift/GabrielLift/DesignSystem/MusclePill.swift`
- Create: `GabrielFuel/GabrielFuel/DesignSystem/MealPill.swift`
- Create: `GabrielFuel/GabrielFuel/DesignSystem/MacroPill.swift`

- [ ] **Step 1: Read source**
  ```bash
  cat /Users/gabs/GabrielLift/GabrielLift/DesignSystem/MusclePill.swift
  ```
  Note the structure (capsule shape, gradient bg from pair, label in `appPill` font, optional `compact: Bool`).

- [ ] **Step 2: Create `MealPill.swift`**

  ```swift
  import SwiftUI

  struct MealPill: View {
      let meal: MealType
      var compact: Bool = false

      var body: some View {
          let pair = meal.pair
          Text(meal.rawValue.uppercased())
              .font(.appPill)
              .tracking(compact ? 0.4 : 0.8)
              .foregroundStyle(pair.fg)
              .padding(.horizontal, compact ? 8 : 10)
              .padding(.vertical, compact ? 4 : 6)
              .background(
                  Capsule(style: .continuous)
                      .fill(
                          LinearGradient(
                              colors: [pair.bg.opacity(0.20), pair.bg.opacity(0.10)],
                              startPoint: .top, endPoint: .bottom
                          )
                      )
              )
              .overlay(
                  Capsule(style: .continuous)
                      .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
              )
      }
  }

  #Preview {
      VStack(spacing: 8) {
          ForEach(MealType.allCases, id: \.self) { MealPill(meal: $0) }
          ForEach(MealType.allCases, id: \.self) { MealPill(meal: $0, compact: true) }
      }
      .padding()
  }
  ```

- [ ] **Step 3: Create `MacroPill.swift`**

  ```swift
  import SwiftUI

  struct MacroPill: View {
      let macro: Macro
      let value: String?  // optional inline value, e.g. "32g"
      var compact: Bool = false

      init(macro: Macro, value: String? = nil, compact: Bool = false) {
          self.macro = macro
          self.value = value
          self.compact = compact
      }

      var body: some View {
          let pair = macro.pair
          HStack(spacing: 6) {
              Text(macro.label.uppercased())
                  .font(.appPill).tracking(compact ? 0.4 : 0.6)
              if let value {
                  Text(value).font(.appNumericSm)
              }
          }
          .foregroundStyle(pair.fg)
          .padding(.horizontal, compact ? 8 : 10)
          .padding(.vertical, compact ? 4 : 6)
          .background(
              Capsule(style: .continuous)
                  .fill(
                      LinearGradient(
                          colors: [pair.bg.opacity(0.20), pair.bg.opacity(0.10)],
                          startPoint: .top, endPoint: .bottom
                      )
                  )
          )
          .overlay(
              Capsule(style: .continuous)
                  .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
          )
      }
  }

  #Preview {
      VStack(spacing: 8) {
          ForEach(Macro.allCases, id: \.self) { MacroPill(macro: $0) }
          ForEach(Macro.allCases, id: \.self) { MacroPill(macro: $0, value: "32g") }
      }
      .padding()
  }
  ```

- [ ] **Step 4: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/DesignSystem/MealPill.swift \
          GabrielFuel/GabrielFuel/DesignSystem/MacroPill.swift
  git commit -m "feat: add MealPill + MacroPill chip components"
  ```

---

## Task 0.6: Port ExerciseThumbnail → FoodThumbnail

Square category thumbnail with duotone gradient + bold rounded letter + SF Symbol watermark + hairline inset. Adapted to food domain.

**Files:**
- Read: `/Users/gabs/GabrielLift/GabrielLift/DesignSystem/ExerciseThumbnail.swift`
- Create: `GabrielFuel/GabrielFuel/DesignSystem/FoodThumbnail.swift`

- [ ] **Step 1: Read source**

  Note: GabrielLift's component takes an `Exercise`, computes a smart-initial from filtered words, derives a tint from `MuscleGroup`, and overlays an SF Symbol watermark from the equipment.

- [ ] **Step 2: Create `FoodThumbnail.swift`**

  ```swift
  import SwiftUI

  struct FoodThumbnail: View {
      let foodName: String
      /// Optional meal context — when provided, tile uses that meal's tonal pair.
      /// When nil (e.g. food DB list), neutral grey from `bgTertiary`.
      let mealContext: MealType?
      let size: CGFloat

      init(foodName: String, mealContext: MealType? = nil, size: CGFloat = 52) {
          self.foodName = foodName
          self.mealContext = mealContext
          self.size = size
      }

      var body: some View {
          ZStack {
              gradient
              Text(initial)
                  .font(.system(size: size * 0.45, weight: .heavy, design: .rounded))
                  .foregroundStyle(fgColor)
              Image(systemName: "fork.knife")
                  .font(.system(size: size * 0.28, weight: .semibold))
                  .foregroundStyle(fgColor.opacity(0.18))
                  .offset(x: size * 0.28, y: size * 0.28)
          }
          .frame(width: size, height: size)
          .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
          .overlay(
              RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                  .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
          )
      }

      private var bgColor: Color {
          mealContext?.pair.bg ?? Color.bgTertiary
      }

      private var fgColor: Color {
          mealContext?.pair.fg ?? Color.textSecondary
      }

      private var gradient: some View {
          LinearGradient(
              colors: [bgColor.opacity(0.20), bgColor.opacity(0.10)],
              startPoint: .top, endPoint: .bottom
          )
      }

      /// Smart initial: filters out generic food stop-words, takes first letter of
      /// the first 1-2 significant words. "Bio Apfel" → "A", "Hähnchen Brust" → "HB".
      private var initial: String {
          let stopWords: Set<String> = [
              "bio", "eco", "öko", "natur", "frisch", "gesund",
              "haltbar", "halbfett", "vollfett", "light", "zero"
          ]
          let words = foodName
              .split { !$0.isLetter }
              .map(String.init)
              .filter { !stopWords.contains($0.lowercased()) && !$0.isEmpty }
          guard !words.isEmpty else { return "·" }
          let letters = words.prefix(2).compactMap { $0.first }.map(String.init)
          return letters.joined().uppercased()
      }
  }

  #Preview {
      HStack(spacing: 12) {
          FoodThumbnail(foodName: "Bio Apfel", mealContext: .breakfast)
          FoodThumbnail(foodName: "Hähnchen Brust", mealContext: .lunch)
          FoodThumbnail(foodName: "Quark", mealContext: nil)
      }
      .padding()
  }
  ```

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/DesignSystem/FoodThumbnail.swift
  git commit -m "feat: add FoodThumbnail with meal-context tinting"
  ```

---

## Task 0.7: Add unit tests for palettes (smoke-test exhaustiveness)

Quick test that every `MealType` and `Macro` case returns a non-default pair. Catches future-added cases that forget to extend the palette.

**Files:**
- Create: `GabrielFuelTests/PaletteTests.swift`

- [ ] **Step 1: Create the test file**

  ```swift
  import Testing
  import SwiftUI
  @testable import GabrielFuel

  @Suite("Palette exhaustiveness")
  struct PaletteTests {

      @Test("Every MealType case has a pair")
      func mealPaletteHasAllCases() {
          for meal in MealType.allCases {
              let pair = meal.pair
              #expect(pair.bg != Color.clear)
              #expect(pair.fg != Color.clear)
          }
      }

      @Test("Every Macro case has a pair")
      func macroPaletteHasAllCases() {
          for macro in Macro.allCases {
              let pair = macro.pair
              #expect(pair.bg != Color.clear)
              #expect(pair.fg != Color.clear)
          }
      }

      @Test("Macro labels are non-empty")
      func macroLabelsNonEmpty() {
          for macro in Macro.allCases {
              #expect(!macro.label.isEmpty)
          }
      }
  }
  ```

- [ ] **Step 2: Run tests**

  Run TEST. Expected: 55 tests pass (52 prior + 3 new), 1 skipped (pre-existing).

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuelTests/PaletteTests.swift
  git commit -m "test: smoke-test palette exhaustiveness for MealType + Macro"
  ```

---

# Stage 1 — Home tab reskin

The dense one. Hero-header, ring+strip hybrid, MealSlot palette, sub-card token use.

## Task 1.1: Add CalorieRingHero component

The smaller iconic ring (radius ~80pt). Teal at 0–99%, warning-red at >100%.

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Home/CalorieRingHero.swift`

- [ ] **Step 1: Write the component**

  ```swift
  import SwiftUI

  struct CalorieRingHero: View {
      let calories: Int
      let goal: Int
      var size: CGFloat = 160

      private var progress: Double {
          guard goal > 0 else { return 0 }
          return Double(calories) / Double(goal)
      }

      private var isOverGoal: Bool { progress > 1.0 }

      private var ringColor: Color {
          isOverGoal ? Color.warningRed : Color.seaGlass
      }

      private var clampedFraction: CGFloat {
          CGFloat(min(progress, 1.0))
      }

      var body: some View {
          ZStack {
              Circle()
                  .stroke(Color.themeBorder, lineWidth: 12)

              Circle()
                  .trim(from: 0, to: clampedFraction)
                  .stroke(
                      ringColor,
                      style: StrokeStyle(lineWidth: 12, lineCap: .round)
                  )
                  .rotationEffect(.degrees(-90))
                  .animation(.easeInOut(duration: 0.4), value: clampedFraction)

              Circle()
                  .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)

              VStack(spacing: 2) {
                  Text("\(calories)")
                      .font(.appNumericLg)
                      .foregroundStyle(Color.textPrimary)
                      .contentTransition(.numericText())
                  Text("kcal")
                      .font(.appPill).tracking(0.6)
                      .foregroundStyle(Color.textTertiary)
                  Text("von \(goal)")
                      .font(.appCaption)
                      .foregroundStyle(Color.textTertiary)
              }
          }
          .frame(width: size, height: size)
          .shadow(
              color: ringColor.opacity(0.20),
              radius: 12, x: 0, y: 4
          )
      }
  }

  #Preview {
      VStack(spacing: 20) {
          CalorieRingHero(calories: 1200, goal: 2000)
          CalorieRingHero(calories: 2100, goal: 2000)
      }
      .padding()
  }
  ```

- [ ] **Step 2: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/CalorieRingHero.swift
  git commit -m "feat: add CalorieRingHero with goal-progress and over-goal warning"
  ```

---

## Task 1.2: Add MacroStatStrip component

3-cell stat strip below the ring (Protein / Carbs / Fat), each cell tinted with macro color.

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Home/MacroStatStrip.swift`

- [ ] **Step 1: Write the component**

  ```swift
  import SwiftUI

  struct MacroStatStrip: View {
      let proteinG: Int
      let carbsG: Int
      let fatG: Int

      var body: some View {
          HStack(spacing: 0) {
              cell(macro: .protein, value: proteinG)
              divider
              cell(macro: .carbs,   value: carbsG)
              divider
              cell(macro: .fat,     value: fatG)
          }
          .padding(.vertical, 16)
          .padding(.horizontal, 8)
          .background(
              RoundedRectangle(cornerRadius: 18, style: .continuous)
                  .fill(Color.bgSecondary)
                  .overlay(
                      RoundedRectangle(cornerRadius: 18, style: .continuous)
                          .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                  )
          )
      }

      private func cell(macro: Macro, value: Int) -> some View {
          VStack(spacing: 6) {
              Text("\(value)g")
                  .font(.appNumericLg)
                  .foregroundStyle(macro.pair.fg)
                  .contentTransition(.numericText())
              Text(macro.label.uppercased())
                  .font(.appPill).tracking(0.6)
                  .foregroundStyle(Color.textTertiary)
          }
          .frame(maxWidth: .infinity)
      }

      private var divider: some View {
          Rectangle()
              .fill(Color.themeBorder)
              .frame(width: 0.5, height: 32)
      }
  }

  #Preview {
      MacroStatStrip(proteinG: 120, carbsG: 240, fatG: 65)
          .padding()
  }
  ```

- [ ] **Step 2: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/MacroStatStrip.swift
  git commit -m "feat: add MacroStatStrip 3-cell summary"
  ```

---

## Task 1.3: Reskin HomeView — hero header + ring/strip hybrid

Apply the centered hero header pattern to HomeView, replace the existing day-summary block with `CalorieRingHero` + `MacroStatStrip`. Drop all inline hex.

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/Home/HomeView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/HomeView.swift`

- [ ] **Step 1: Read the existing HomeView**

  ```bash
  cat GabrielFuel/GabrielFuel/Views/Home/HomeView.swift
  ```

  Note where the day summary header currently appears (likely uses `DaySummaryHeader` view), the day-nav arrows, and any inline `Color(hex: "#FF9A00")` (multiple — see grep result in spec).

- [ ] **Step 2: Replace the header block with hero pattern + ring/strip**

  Find the section that renders the day's calorie summary at the top (likely a `DaySummaryHeader` invocation). Replace it with:

  ```swift
  // Centered hero header
  VStack(spacing: 4) {
      Text("HEUTE")
          .font(.appPill).tracking(1.5)
          .foregroundStyle(Color.seaGlass)
      Text(headerDateString)
          .font(.appHero)
          .foregroundStyle(Color.textPrimary)
  }
  .frame(maxWidth: .infinity)
  .padding(.vertical, 12)

  // Ring + Strip hybrid
  VStack(spacing: 16) {
      CalorieRingHero(
          calories: viewModel.totalCalories,
          goal: settings.dailyCalorieGoal
      )
      MacroStatStrip(
          proteinG: viewModel.totalProtein,
          carbsG: viewModel.totalCarbs,
          fatG: viewModel.totalFat
      )
  }
  .padding(.horizontal, 16)
  ```

  Where `headerDateString` is a computed property that returns:
  - "Heute" if isToday
  - "Gestern" if yesterday
  - Formatted date (e.g. "Mo, 5. Mai") otherwise

  Add this property to HomeView:
  ```swift
  private var headerDateString: String {
      let cal = Calendar.current
      if cal.isDateInToday(currentDate) { return "Heute" }
      if cal.isDateInYesterday(currentDate) { return "Gestern" }
      let f = DateFormatter()
      f.locale = Locale(identifier: "de_DE")
      f.dateFormat = "EE, d. MMM"
      return f.string(from: currentDate)
  }
  ```

  (Adjust the property name `currentDate` to match the existing variable used by the swipe-day navigation. If the variable name differs, use the existing one.)

- [ ] **Step 3: Strip inline hex from HomeView**

  Search for `Color(hex:` in HomeView and replace per this mapping:
  - `Color(hex: "#FF9A00")` → `Color.seaGlass`
  - `Color(hex: "#FF6B00")` (when paired in a gradient) → `Color.seaGlass.opacity(0.7)` or remove the second stop and use a flat seaGlass — judgment call per gradient context
  - Any orange-family hex used for "today" highlight → `Color.seaGlass`
  - The 0.09/0.03 gradient stops at lines 320-321 → `Color.seaGlass.opacity(0.09)` / `.opacity(0.03)`

  Also: the `+ Add` floating button gradient (around line 98-103) — replace with brand-Teal:
  ```swift
  .background(
      LinearGradient(
          colors: [Color.seaGlass, Color.seaGlass.opacity(0.85)],
          startPoint: .top, endPoint: .bottom
      )
  )
  .shadow(color: Color.seaGlass.opacity(0.35), radius: 8, y: 4)
  ```

- [ ] **Step 4: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`. If `viewModel.totalProtein` etc. don't exist on the existing `HomeViewModel`, add them — they should sum macros across the day's entries (this is a pure refactor; the totals already get computed somewhere — find and reuse).

- [ ] **Step 5: Manual smoke-test on simulator**

  Open Xcode, run on iPhone 17 simulator. Verify:
  - Hero header shows "HEUTE" overline + date
  - Ring is smaller (~160pt) and Sea Glass Teal
  - Stat strip below shows 3 macros with their distinct palette colors
  - Ring turns red when calories > goal (test by adding entries that exceed)

- [ ] **Step 6: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/HomeView.swift
  git add GabrielFuel/GabrielFuel/ViewModels/HomeViewModel.swift  # if modified
  git commit -m "feat(home): hero header + CalorieRingHero/MacroStatStrip hybrid"
  ```

---

## Task 1.4: Reskin MealSlotView with MealPalette

Replace the inline hex per-meal color mapping with `MealPalette` lookups. Add subtle meal-tinted background to the slot card.

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/Home/MealSlotView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/MealSlotView.swift`

- [ ] **Step 1: Read the existing file**

  ```bash
  cat GabrielFuel/GabrielFuel/Views/Home/MealSlotView.swift
  ```

  Note the existing `accentColor` computed property using `Color(hex:)` per meal case.

- [ ] **Step 2: Apply the changes**

  Delete the existing `accentColor` switch (lines ~5-10). Replace with `meal.pair` accesses where the color is used. Examples:

  ```swift
  // Old:
  // .foregroundStyle(accentColor)

  // New:
  .foregroundStyle(meal.pair.fg)
  ```

  Wrap the slot's content in a `.premiumCard()` background that uses the meal's pair as a gradient tint:

  ```swift
  .padding(14)
  .background(
      RoundedRectangle(cornerRadius: 16, style: .continuous)
          .fill(
              LinearGradient(
                  colors: [meal.pair.bg.opacity(0.12), meal.pair.bg.opacity(0.05)],
                  startPoint: .top, endPoint: .bottom
              )
          )
          .overlay(
              RoundedRectangle(cornerRadius: 16, style: .continuous)
                  .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
          )
  )
  ```

  Replace the meal title presentation with a `MealPill`:
  ```swift
  MealPill(meal: meal, compact: true)
  ```
  (placed in the top-leading slot of the card, keeping the existing kcal subtotal beside it)

  Use `FoodThumbnail` for each entry's leading element when rendering individual `LogEntry` rows inside the slot:
  ```swift
  FoodThumbnail(foodName: entry.foodName, mealContext: meal, size: 36)
  ```

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Manual smoke-test**

  Verify each meal slot now has its distinct tonal background (Coral cream / Warm sand / Dusky indigo / Sage olive). Pill renders correctly. Food thumbnails show meal-tinted letter tiles.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/MealSlotView.swift
  git commit -m "refactor(home): MealSlotView uses MealPalette + MealPill + FoodThumbnail"
  ```

---

## Task 1.5: Reskin MacroBarView with MacroPalette + delete DaySummaryHeader

`MacroBarView` currently uses 3 inline hex colors. `DaySummaryHeader` has been replaced by Task 1.3's hero + ring/strip — verify it's no longer referenced and delete.

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Home/MacroBarView.swift`
- Delete: `GabrielFuel/GabrielFuel/Views/Home/DaySummaryHeader.swift` (if no longer referenced)

- [ ] **Step 1: Replace inline hex in MacroBarView**

  Read the file:
  ```bash
  cat GabrielFuel/GabrielFuel/Views/Home/MacroBarView.swift
  ```

  Replace:
  - `Color(hex: "#4A90D9")` → `Macro.protein.pair.fg`
  - `Color(hex: "#F5A623")` → `Macro.carbs.pair.fg`
  - `Color(hex: "#D0021B")` → `Macro.fat.pair.fg`

  Also pass through the `macro` enum so the row builder gets the label from `macro.label` instead of inline string literals.

- [ ] **Step 2: Verify DaySummaryHeader has no remaining references**

  ```bash
  grep -rn "DaySummaryHeader" GabrielFuel/GabrielFuel --include="*.swift"
  ```
  Expected: only the file's own declaration. If empty (after Task 1.3 stripped it from HomeView), proceed to delete:
  ```bash
  rm GabrielFuel/GabrielFuel/Views/Home/DaySummaryHeader.swift
  ```
  If references remain, route them through Task 1.3's hero pattern instead (extend Task 1.3 inline rather than keeping the old header).

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/MacroBarView.swift
  git rm GabrielFuel/GabrielFuel/Views/Home/DaySummaryHeader.swift  # if deleted
  git commit -m "refactor(home): MacroBarView uses MacroPalette; remove DaySummaryHeader"
  ```

---

## Task 1.6: Reskin remaining Home sub-cards (Water, TargetReached, etc.) with tokens

Apply `.premiumCard()` chrome and replace any inline orange/hex with `Color.seaGlass`. Sweep WaterCard, TargetReachedCard, EditTargetSheet, AddWaterSheet, EditLogEntrySheet, AddFoodSheet, NewFoodItemView.

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Home/WaterCard.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/TargetReachedCard.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/EditTargetSheet.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/AddWaterSheet.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/EditLogEntrySheet.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/AddFoodSheet.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/NewFoodItemView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/WorkoutSummaryCard.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/WorkoutDetailSheet.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/LogWorkoutSheet.swift`

- [ ] **Step 1: For each file, apply this rubric**

  1. Replace any `.font(.headline)` / `.font(.title)` with the closest `appHeadline` / `appTitle` token.
  2. Replace any `Color(hex: "...")` orange/amber-ish hex with `Color.seaGlass`.
  3. Replace any `Color(hex: "...")` per-macro hex with `Macro.<case>.pair.fg`.
  4. Replace any `RoundedRectangle().fill(Color.white)` card chrome with `.premiumCard()` modifier.
  5. Replace any `.background(Color.gray.opacity(0.x))` borders with `Color.themeBorder` + 0.5pt stroke.

  In `EditLogEntrySheet.swift` specifically (lines 75-77 per spec grep):
  ```swift
  // Old:
  macroRow("Protein", value: protein, color: Color(hex: "#4A90D9"))
  macroRow("Kohlenhydrate", value: carbs, color: Color(hex: "#F5A623"))
  macroRow("Fett", value: fat, color: Color(hex: "#D0021B"))

  // New:
  macroRow(.protein, value: protein)
  macroRow(.carbs,   value: carbs)
  macroRow(.fat,     value: fat)
  ```
  And update `macroRow` signature to take `Macro` and pull color/label from it:
  ```swift
  private func macroRow(_ macro: Macro, value: Double) -> some View {
      HStack {
          Text(macro.label).foregroundStyle(macro.pair.fg)
          Spacer()
          Text("\(Int(value))g").font(.appNumericSm)
      }
  }
  ```

  In `AddFoodSheet.swift`: do not yet swap `.searchable` for `SearchField` — that's Stage 5's job. Leave the sheet's main flow unchanged; only update colors and font tokens here.

- [ ] **Step 2: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/
  git commit -m "refactor(home): remaining sub-cards use AppTheme tokens + MacroPalette"
  ```

---

# Stage 2 — Stats tab reskin

Hero header + chart palette discipline + AllAdjustments visual upgrade.

## Task 2.1: Apply hero header + token sweep to StatsView

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/StatsView.swift`

- [ ] **Step 1: Read the existing StatsView**

- [ ] **Step 2: Replace the navigation title with hero header**

  Find the `NavigationStack` / `.navigationTitle("Statistiken")` block. Replace the navigation title with the hero pattern:
  ```swift
  VStack(spacing: 4) {
      Text("STATISTIKEN")
          .font(.appPill).tracking(1.5)
          .foregroundStyle(Color.seaGlass)
      Text("Verlauf")
          .font(.appHero)
          .foregroundStyle(Color.textPrimary)
  }
  .frame(maxWidth: .infinity).padding(.vertical, 12)
  ```
  Set `.navigationBarTitleDisplayMode(.inline)` and clear the inline title (or use a small monochrome text if the bar is still visible).

- [ ] **Step 3: Token sweep**

  Apply the same rubric as Task 1.6: hex → tokens, system fonts → app fonts.

- [ ] **Step 4: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Stats/StatsView.swift
  git commit -m "refactor(stats): hero header + token sweep on StatsView"
  ```

---

## Task 2.2: Reskin CalorieChartView with macro palette + Teal goal line

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/Stats/CalorieChartView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/CalorieChartView.swift`

- [ ] **Step 1: Read the file** to understand which Swift Charts marks are used (BarMark for daily kcal, RuleMark for goal-line, etc.)

- [ ] **Step 2: Apply the chart palette**

  - Bar fill for "logged" days → `Macro.carbs.pair.fg` (saffron gold). Bar fill for "empty" days → `Color.themeBorder`.
  - Goal-line `RuleMark`: stroke `Color.seaGlass` with `StrokeStyle(lineWidth: 1, dash: [4, 4])`.
  - Over-goal day: replace bar fill with `Color.warningRed`.

  Example:
  ```swift
  Chart(days) { day in
      BarMark(
          x: .value("Tag", day.date),
          y: .value("Kalorien", day.calories)
      )
      .foregroundStyle(barColor(for: day))

      RuleMark(y: .value("Ziel", goal))
          .foregroundStyle(Color.seaGlass)
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
  }

  // ...
  private func barColor(for day: DayPoint) -> Color {
      if day.calories == 0 { return Color.themeBorder }
      if day.calories > goal { return Color.warningRed }
      return Macro.carbs.pair.fg
  }
  ```

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Stats/CalorieChartView.swift
  git commit -m "refactor(stats): CalorieChart uses Macro-Carbs gold + Teal goal-line"
  ```

---

## Task 2.3: Reskin MacroTrendView with macro palette

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/MacroTrendView.swift`

- [ ] **Step 1: Read the file**

- [ ] **Step 2: Each macro line gets its semantic color**

  ```swift
  LineMark(
      x: .value("Tag", point.date),
      y: .value("Protein", point.proteinG),
      series: .value("Macro", "Protein")
  )
  .foregroundStyle(Macro.protein.pair.fg)

  LineMark(
      x: .value("Tag", point.date),
      y: .value("Carbs", point.carbsG),
      series: .value("Macro", "Carbs")
  )
  .foregroundStyle(Macro.carbs.pair.fg)

  LineMark(
      x: .value("Tag", point.date),
      y: .value("Fat", point.fatG),
      series: .value("Macro", "Fett")
  )
  .foregroundStyle(Macro.fat.pair.fg)
  ```

  Legend should use `MacroPill` instances rather than the default Swift Charts legend if a custom legend is rendered.

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Stats/MacroTrendView.swift
  git commit -m "refactor(stats): MacroTrendView lines use MacroPalette"
  ```

---

## Task 2.4: Stats sub-views token sweep (Insights, AllAdjustments, AddWeight, TimeRangePicker)

`InsightsView.swift` has an inline orange gradient. `AllAdjustmentsView` and `AddWeightSheet` need card chrome. `TimeRangePicker` may use a system Picker — note for Stage 5 (replace with SelectionSheet then).

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/InsightsView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/AllAdjustmentsView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/AddWeightSheet.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/TimeRangePicker.swift`

- [ ] **Step 1: InsightsView**

  Replace lines ~98:
  ```swift
  // Old:
  colors: [Color(hex: "#FF6B00"), Color(hex: "#FFAA00")],

  // New:
  colors: [Color.seaGlass, Color.seaGlass.opacity(0.7)],
  ```

  Apply `.premiumCard()` chrome to insight cards (streak, best/worst day, weekday heatmap, consistency).

- [ ] **Step 2: AllAdjustmentsView**

  Each adjustment row → `.premiumCard()` chrome with `appHeadline` for the date+delta and `appBody` for the rationale text. The "applied" indicator (currently maybe a checkmark) → small `seaGlass`-tinted check chip.

- [ ] **Step 3: AddWeightSheet**

  Hero overline + title pattern at top:
  ```swift
  VStack(spacing: 4) {
      Text("GEWICHT").font(.appPill).tracking(1.5).foregroundStyle(Color.seaGlass)
      Text("Neuer Eintrag").font(.appTitle).foregroundStyle(Color.textPrimary)
  }
  ```
  Primary "Speichern" button → `Color.seaGlass` filled with shadow.

- [ ] **Step 4: TimeRangePicker**

  Token sweep only here. Actual replacement with `SelectionSheet` happens in Stage 5.

- [ ] **Step 5: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Stats/
  git commit -m "refactor(stats): InsightsView, AllAdjustments, AddWeightSheet use tokens"
  ```

---

# Stage 3 — Food DB tab reskin

## Task 3.1: Apply hero header + SearchField to FoodDatabaseView

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodDatabaseView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodDatabaseView.swift`

- [ ] **Step 1: Add hero header**

  ```swift
  VStack(spacing: 4) {
      Text("LEBENSMITTEL")
          .font(.appPill).tracking(1.5)
          .foregroundStyle(Color.seaGlass)
      Text("Datenbank")
          .font(.appHero)
          .foregroundStyle(Color.textPrimary)
  }
  .frame(maxWidth: .infinity).padding(.vertical, 12)
  ```

- [ ] **Step 2: Replace `.searchable` with `SearchField`**

  Remove `.searchable(text: $query, prompt: "...")` from the view's modifier chain. Add at the top of the content (below hero header):
  ```swift
  SearchField(text: $query, placeholder: "Lebensmittel suchen")
      .padding(.horizontal, 16)
  ```

  Verify the existing search filtering binding is `@State var query: String` (or similar). If currently using SwiftUI `searchable` infrastructure, just replace the binding source.

- [ ] **Step 3: Strip inline hex (lines ~176-181 per spec grep)**

  Replace the `+` floating button gradient with `Color.seaGlass` (mirror Task 1.3 step 3).

- [ ] **Step 4: Replace each food row's leading icon with FoodThumbnail**

  ```swift
  FoodThumbnail(foodName: foodItem.name, mealContext: nil, size: 44)
  ```

- [ ] **Step 5: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodDatabaseView.swift
  git commit -m "refactor(food-db): hero header + SearchField + FoodThumbnail rows"
  ```

---

## Task 3.2: Reskin FoodItemDetailView with macro chips

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodItemDetailView.swift`

- [ ] **Step 1: Read the file**

- [ ] **Step 2: Replace macro display with MacroPill chips**

  Wherever the detail shows protein/carbs/fat values, render them as a `HStack` of `MacroPill(macro:value:)`:
  ```swift
  HStack(spacing: 8) {
      MacroPill(macro: .protein, value: "\(Int(item.protein))g")
      MacroPill(macro: .carbs,   value: "\(Int(item.carbs))g")
      MacroPill(macro: .fat,     value: "\(Int(item.fat))g")
  }
  ```

- [ ] **Step 3: Token sweep** (fonts, hex)

- [ ] **Step 4: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/FoodDatabase/FoodItemDetailView.swift
  git commit -m "refactor(food-db): FoodItemDetail uses MacroPill chips"
  ```

---

## Task 3.3: Reskin recipe views (RecipeBuilder, RecipeList, LogRecipeSheet)

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/FoodDatabase/RecipeBuilderView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/FoodDatabase/RecipeListView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/FoodDatabase/LogRecipeSheet.swift`

- [ ] **Step 1: Token sweep on each**

  - Apply rubric from Task 1.6.
  - For `LogRecipeSheet.swift` lines 78/81/84 (per spec grep): same macro replacement as in Task 1.6 step 1.
  - For `RecipeBuilderView`: any system `Picker(.menu)` for portion units stays (Stage 5 replaces).

- [ ] **Step 2: Use FoodThumbnail in RecipeListView rows**

  ```swift
  FoodThumbnail(foodName: recipe.name, mealContext: nil, size: 44)
  ```

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/FoodDatabase/
  git commit -m "refactor(food-db): recipe views use tokens + MacroPalette"
  ```

---

# Stage 4 — Settings + Onboarding reskin

## Task 4.1: Reskin SettingsView with Letter-Tile icons in Teal

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift`

- [ ] **Step 1: Add hero header**

  ```swift
  VStack(spacing: 4) {
      Text("EINSTELLUNGEN")
          .font(.appPill).tracking(1.5)
          .foregroundStyle(Color.seaGlass)
      Text("Konfiguration")
          .font(.appHero)
          .foregroundStyle(Color.textPrimary)
  }
  ```

- [ ] **Step 2: Each settings row gets a Letter-Tile leading icon**

  Replace any system-image leading icons with the LetterTile pattern from spec §7 (GabrielLift's reference):

  ```swift
  func settingsTile(systemImage: String, tint: Color, size: CGFloat = 32) -> some View {
      ZStack {
          LinearGradient(
              colors: [tint.opacity(0.20), tint.opacity(0.10)],
              startPoint: .top, endPoint: .bottom
          )
          .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
          Image(systemName: systemImage)
              .font(.system(size: size * 0.55, weight: .heavy))
              .foregroundStyle(tint)
      }
      .frame(width: size, height: size)
      .overlay(
          RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
              .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
      )
  }
  ```

  Use it for each settings row:
  ```swift
  HStack(spacing: 12) {
      settingsTile(systemImage: "scalemass.fill", tint: .seaGlass)
      VStack(alignment: .leading) {
          Text("Kalorienziel").font(.appHeadline)
          Text("\(goal) kcal").font(.appCaption).foregroundStyle(Color.textTertiary)
      }
  }
  ```

  Most tiles use `.seaGlass` as tint. Reserve color variation for entries that have a meaningful category — e.g. an Apple Health row may use `Color.healthKitRed` as its tile tint.

- [ ] **Step 3: Token sweep** (System pickers / alerts stay for Stage 5; just colors and fonts here.)

- [ ] **Step 4: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift
  git commit -m "refactor(settings): hero header + Letter-Tile icons in Teal"
  ```

---

## Task 4.2: Reskin Settings sub-sheets

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/CalorieGoalDetailSheet.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/NotificationSettingsView.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/AdaptiveModeIntroSheet.swift`

- [ ] **Step 1: Each sheet gets hero overline + title at top**

  ```swift
  VStack(spacing: 4) {
      Text("OVERLINE_PER_SHEET").font(.appPill).tracking(1.5).foregroundStyle(Color.seaGlass)
      Text("Title per sheet").font(.appTitle).foregroundStyle(Color.textPrimary)
  }
  ```

  Per-sheet labels:
  - CalorieGoalDetailSheet: "KALORIENZIEL" / "Detail"
  - NotificationSettingsView: "ERINNERUNGEN" / "Konfiguration"
  - AdaptiveModeIntroSheet: "ADAPTIVER MODUS" / "So funktioniert's"

- [ ] **Step 2: Token sweep**

- [ ] **Step 3: Primary CTAs use Sea Glass Teal**

  ```swift
  Button("Aktivieren") { activate() }
      .frame(maxWidth: .infinity).padding(.vertical, 14)
      .background(Color.seaGlass)
      .foregroundStyle(.white)
      .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      .shadow(color: Color.seaGlass.opacity(0.25), radius: 14, y: 6)
  ```

- [ ] **Step 4: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Settings/CalorieGoalDetailSheet.swift \
          GabrielFuel/GabrielFuel/Views/Settings/NotificationSettingsView.swift \
          GabrielFuel/GabrielFuel/Views/Settings/AdaptiveModeIntroSheet.swift
  git commit -m "refactor(settings): sub-sheets use hero overline pattern + tokens"
  ```

---

## Task 4.3: Reskin AdaptiveOnboarding (Tier 1 + Tier 2)

These currently have the most inline hex per spec grep. Most-impactful visual upgrade in the settings tree.

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier1View.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier2View.swift`

- [ ] **Step 1: Read both files**, identify all inline `Color(hex:)` and rebuild against tokens

- [ ] **Step 2: Apply hero pattern + token sweep**

  Each Tier view is a multi-step flow. Each step:
  - Top: hero overline `appPill .tracking(1.5)` + `appTitle`
  - Body content with `appBody` text
  - CTA button at bottom in `seaGlass`

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier1View.swift \
          GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier2View.swift
  git commit -m "refactor(settings): adaptive onboarding tiers reskinned to tokens"
  ```

---

## Task 4.4: Reskin OnboardingFlow (first-launch flow)

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/Onboarding/OnboardingFlow.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Onboarding/OnboardingFlow.swift`

- [ ] **Step 1: Read the existing file** to understand the 6-screen structure

- [ ] **Step 2: Each screen gets hero pattern + token sweep**

  Reuse the per-screen pattern from Task 4.2 step 1. Permission-prompt screens (HealthKit, Notifications) — verify they show the in-app rationale BEFORE calling `requestAuthorization`. If any screen jumps straight to `requestAuthorization` with no rationale screen, restructure to add one. The pattern:

  ```swift
  // Rationale screen
  VStack(spacing: 16) {
      Text("APPLE HEALTH").font(.appPill).tracking(1.5).foregroundStyle(Color.seaGlass)
      Text("Kalorien & Gewicht synchronisieren?").font(.appTitle)
      Text("Wir lesen Schritte und schreiben deine Kalorien zurück. Funktioniert auch ohne — kannst du jederzeit später aktivieren.").font(.appBody).foregroundStyle(Color.textSecondary)
  }
  // ...
  Button("Erlauben") { requestHealthKit() }       // calls auth
  Button("Vielleicht später") { skip() }
  ```

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Manual smoke-test**: delete app from simulator, reinstall, verify onboarding flow looks coherent end-to-end.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Onboarding/OnboardingFlow.swift
  git commit -m "refactor(onboarding): first-launch flow uses tokens + soft-permission pattern"
  ```

---

# Stage 5 — Sheet/Picker/Searchable audit

Sweep across the codebase, replacing every `.alert`, `.confirmationDialog`, `Picker(.menu)`, and `.searchable` with the bespoke equivalents from `DesignSystem/`.

## Task 5.1: Audit + replace `.alert` and `.confirmationDialog`

**Files:** All `.swift` files under `GabrielFuel/GabrielFuel/Views/`

- [ ] **Step 1: List every alert/dialog**
  ```bash
  grep -rn "\.alert(" GabrielFuel/GabrielFuel/Views --include="*.swift"
  grep -rn "\.confirmationDialog(" GabrielFuel/GabrielFuel/Views --include="*.swift"
  ```
  Output: a list of view files + line numbers.

- [ ] **Step 2: For each match, replace inline**

  Pattern:
  ```swift
  // Old:
  .alert("Eintrag löschen?", isPresented: $showDeleteAlert) {
      Button("Löschen", role: .destructive) { confirmDelete() }
      Button("Abbrechen", role: .cancel) { }
  } message: {
      Text("Diese Aktion kann nicht rückgängig gemacht werden.")
  }

  // New:
  .sheet(isPresented: $showDeleteAlert) {
      ConfirmSheet(
          title: "Eintrag löschen?",
          message: "Diese Aktion kann nicht rückgängig gemacht werden.",
          actions: [
              .init(label: "Löschen",   role: .destructive, handler: { confirmDelete() }),
              .init(label: "Abbrechen", role: .neutral,     handler: { })
          ]
      )
      .presentationDetents([.height(280)])
      .presentationDragIndicator(.hidden)
  }
  ```

  For `.confirmationDialog`: same pattern, the actions array carries all options.

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Verify nothing missed**
  ```bash
  grep -rn "\.alert(" GabrielFuel/GabrielFuel/Views --include="*.swift" | grep -v "^Binary"
  ```
  Expected: no remaining matches (or only matches that are unrelated, e.g. `.alertDialog` if any custom thing exists — rare).

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/
  git commit -m "refactor: replace .alert + .confirmationDialog with ConfirmSheet"
  ```

---

## Task 5.2: Audit + replace `Picker(.menu)` and `.searchable`

- [ ] **Step 1: List Pickers**
  ```bash
  grep -rn "Picker(" GabrielFuel/GabrielFuel/Views --include="*.swift"
  ```

  For each `Picker` with `.pickerStyle(.menu)` or default-rendered-as-menu (inside `Form` etc.): replace with `SelectionSheet`.

  Example — TimeRangePicker.swift:
  ```swift
  // Old (rough sketch):
  Picker("Zeitraum", selection: $range) {
      Text("7 Tage").tag(TimeRange.week)
      Text("30 Tage").tag(TimeRange.month)
      Text("90 Tage").tag(TimeRange.quarter)
      Text("Eigener").tag(TimeRange.custom)
  }
  .pickerStyle(.menu)

  // New: a button that triggers a SelectionSheet
  Button {
      showSheet = true
  } label: {
      HStack {
          Text(range.label).font(.appHeadline)
          Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
      }
  }
  .sheet(isPresented: $showSheet) {
      SelectionSheet(
          overline: "ZEITRAUM",
          title: "Auswahl",
          options: TimeRange.allCases.map { ($0, $0.label) },
          selected: $range
      )
      .presentationDetents([.height(360)])
      .presentationDragIndicator(.hidden)
  }
  ```

  Where `TimeRange` is the existing enum and gains a `label: String` property.

  Pickers for portion units, weight units, etc. follow the same pattern.

- [ ] **Step 2: List searchables**
  ```bash
  grep -rn "\.searchable(" GabrielFuel/GabrielFuel/Views --include="*.swift"
  ```

  Most likely already gone after Task 3.1 (FoodDatabaseView), but any remaining instances → replace with `SearchField` per Task 3.1 step 2.

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Test**

  Run TEST. Expected: 55 tests pass.

- [ ] **Step 5: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/
  git commit -m "refactor: replace Picker(.menu) with SelectionSheet, .searchable with SearchField"
  ```

---

# Stage 6 — Custom action-centred tab bar

## Task 6.1: Create AddFoodActionSheet

Bottom sheet with 4 large action cards. Opened by the center "+" tab button.

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Components/AddFoodActionSheet.swift`

- [ ] **Step 1: Create directory if needed**
  ```bash
  mkdir -p GabrielFuel/GabrielFuel/Views/Components
  ```

- [ ] **Step 2: Write the sheet**

  ```swift
  import SwiftUI

  enum AddFoodPath: Hashable {
      case search, barcode, quick, recipe
  }

  struct AddFoodActionSheet: View {
      @Binding var selectedPath: AddFoodPath?
      @Environment(\.dismiss) private var dismiss

      var body: some View {
          VStack(spacing: 16) {
              VStack(spacing: 4) {
                  Text("LOGGEN")
                      .font(.appPill).tracking(1.5)
                      .foregroundStyle(Color.seaGlass)
                  Text("Was hast du gegessen?")
                      .font(.appTitle)
                      .foregroundStyle(Color.textPrimary)
              }
              .padding(.top, 24)

              VStack(spacing: 12) {
                  actionCard(
                      icon: "magnifyingglass",
                      title: "Lebensmittel suchen",
                      subtitle: "Lokal + OpenFoodFacts",
                      tint: Color.seaGlass,
                      path: .search
                  )
                  actionCard(
                      icon: "barcode.viewfinder",
                      title: "Barcode scannen",
                      subtitle: "Kamera",
                      tint: MealType.dinner.pair.bg,
                      path: .barcode
                  )
                  actionCard(
                      icon: "bolt.fill",
                      title: "Nur Kalorien",
                      subtitle: "Quick-Add",
                      tint: MealType.breakfast.pair.bg,
                      path: .quick
                  )
                  actionCard(
                      icon: "book.fill",
                      title: "Rezept loggen",
                      subtitle: "Gespeicherte Mahlzeit",
                      tint: MealType.snack.pair.bg,
                      path: .recipe
                  )
              }
              .padding(.horizontal, 16)

              Spacer(minLength: 24)
          }
          .background(Color.bgPrimary.ignoresSafeArea())
      }

      private func actionCard(
          icon: String, title: String, subtitle: String,
          tint: Color, path: AddFoodPath
      ) -> some View {
          Button {
              selectedPath = path
              dismiss()
          } label: {
              HStack(spacing: 14) {
                  ZStack {
                      LinearGradient(
                          colors: [tint.opacity(0.20), tint.opacity(0.10)],
                          startPoint: .top, endPoint: .bottom
                      )
                      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                      Image(systemName: icon)
                          .font(.system(size: 22, weight: .heavy))
                          .foregroundStyle(tint)
                  }
                  .frame(width: 48, height: 48)
                  .overlay(
                      RoundedRectangle(cornerRadius: 12, style: .continuous)
                          .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                  )

                  VStack(alignment: .leading, spacing: 2) {
                      Text(title).font(.appHeadline).foregroundStyle(Color.textPrimary)
                      Text(subtitle).font(.appCaption).foregroundStyle(Color.textTertiary)
                  }
                  Spacer()
                  Image(systemName: "chevron.right")
                      .font(.system(size: 14, weight: .bold))
                      .foregroundStyle(Color.textTertiary)
              }
              .padding(14)
              .background(
                  RoundedRectangle(cornerRadius: 16, style: .continuous)
                      .fill(Color.bgSecondary)
                      .overlay(
                          RoundedRectangle(cornerRadius: 16, style: .continuous)
                              .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                      )
              )
          }
          .buttonStyle(.plain)
      }
  }

  #Preview {
      AddFoodActionSheet(selectedPath: .constant(nil))
  }
  ```

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Components/AddFoodActionSheet.swift
  git commit -m "feat: add AddFoodActionSheet for 4 logging paths"
  ```

---

## Task 6.2: Create CustomTabBar + replace TabView in ContentView

**Files:**
- Read: `/Users/gabs/GabrielLift/GabrielLift/Views/Components/CustomTabBar.swift`
- Create: `GabrielFuel/GabrielFuel/Views/Components/CustomTabBar.swift`
- Modify: `GabrielFuel/GabrielFuel/ContentView.swift`

- [ ] **Step 1: Read GabrielLift's CustomTabBar**

  ```bash
  cat /Users/gabs/GabrielLift/GabrielLift/Views/Components/CustomTabBar.swift
  ```

  Note its structure: side tabs as `(icon, label, tag)` tuples, centre big-button binding, safe-area handling.

- [ ] **Step 2: Adapt for GabrielFuel**

  ```swift
  import SwiftUI

  struct CustomTabBar: View {
      @Binding var selectedTab: Int
      @Binding var showAddSheet: Bool

      private let tabs: [(icon: String, label: String, tag: Int)] = [
          ("house.fill",      "Heute",        0),
          ("chart.bar.fill",  "Statistiken",  1),
          // tag 2 reserved for the centre + button
          ("fork.knife",      "Lebensmittel", 3),
          ("gearshape.fill",  "Einstellungen",4),
      ]

      var body: some View {
          HStack(spacing: 0) {
              tabButton(icon: tabs[0].icon, label: tabs[0].label, tag: 0)
              tabButton(icon: tabs[1].icon, label: tabs[1].label, tag: 1)

              centerButton

              tabButton(icon: tabs[2].icon, label: tabs[2].label, tag: 3)
              tabButton(icon: tabs[3].icon, label: tabs[3].label, tag: 4)
          }
          .padding(.horizontal, 8)
          .padding(.top, 8)
          .padding(.bottom, 8)
          .background(
              Color.bgPrimary
                  .overlay(
                      Rectangle()
                          .fill(Color.themeBorder)
                          .frame(height: 0.5),
                      alignment: .top
                  )
                  .ignoresSafeArea(edges: .bottom)
          )
      }

      private func tabButton(icon: String, label: String, tag: Int) -> some View {
          Button {
              selectedTab = tag
          } label: {
              VStack(spacing: 2) {
                  Image(systemName: icon).font(.system(size: 18, weight: .heavy))
                  Text(label).font(.appPill).tracking(0.3)
              }
              .foregroundStyle(selectedTab == tag ? Color.seaGlass : Color.textTertiary)
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.plain)
      }

      private var centerButton: some View {
          Button {
              showAddSheet = true
          } label: {
              ZStack {
                  Circle()
                      .fill(Color.seaGlass)
                      .frame(width: 56, height: 56)
                      .shadow(color: Color.seaGlass.opacity(0.35), radius: 10, y: 4)
                  Image(systemName: "plus")
                      .font(.system(size: 24, weight: .heavy))
                      .foregroundStyle(.white)
              }
              .frame(maxWidth: .infinity)
              .offset(y: -12)
          }
          .buttonStyle(.plain)
      }
  }
  ```

- [ ] **Step 3: Replace ContentView's TabView**

  ```swift
  import SwiftUI
  import SwiftData

  struct ContentView: View {
      @Environment(\.modelContext) private var modelContext
      @EnvironmentObject private var healthKitService: HealthKitService
      @Query private var settings: [UserSettings]
      @Query private var weightEntries: [WeightEntry]
      @Query private var entries: [LogEntry]

      @State private var selectedTab: Int = 0
      @State private var showAddSheet: Bool = false
      @State private var addPath: AddFoodPath? = nil

      // existing currentSettings + shouldShowOnboarding helpers stay

      var body: some View {
          ZStack(alignment: .bottom) {
              Group {
                  switch selectedTab {
                  case 0: HomeView()
                  case 1: StatsView()
                  case 3: FoodDatabaseView()
                  case 4: SettingsView()
                  default: HomeView()
                  }
              }
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .padding(.bottom, 96)

              CustomTabBar(selectedTab: $selectedTab, showAddSheet: $showAddSheet)
          }
          .sheet(isPresented: $showAddSheet) {
              AddFoodActionSheet(selectedPath: $addPath)
                  .presentationDetents([.medium])
                  .presentationDragIndicator(.visible)
          }
          .onChange(of: addPath) { _, newPath in
              guard let p = newPath else { return }
              // Route to the appropriate flow.
              // For now: switch to Home tab and let HomeView present the add flow,
              // OR present the corresponding sheet inline.
              // Concrete routing depends on existing AddFoodSheet API; reuse it.
              selectedTab = 0
              addPath = nil
              // TODO equivalent: HomeView observes a binding/notification
              // to show the right sub-sheet for `p`. If existing HomeView already
              // has @State bindings for AddFoodSheet, surface them via @AppStorage
              // or an environment object so this view can flip them.
              // **Implementation: route via a shared `AddFoodCoordinator` ObservableObject
              // injected into HomeView's environment; HomeView reads `coordinator.pendingPath`
              // and presents accordingly. Add the coordinator class in this task.**
          }
          .fullScreenCover(isPresented: .constant(shouldShowOnboarding)) {
              OnboardingFlow(settings: currentSettings)
          }
          .task { /* existing HK weight import task — unchanged */ }
      }
  }

  /// Coordinator that bridges the centre-tab `+` button to the HomeView's existing
  /// add-food sheets. Inject once at the app root.
  final class AddFoodCoordinator: ObservableObject {
      @Published var pendingPath: AddFoodPath? = nil
  }
  ```

  Inject the coordinator at app root (`GabrielFuelApp.swift`):
  ```swift
  @StateObject private var addFoodCoordinator = AddFoodCoordinator()

  // in body:
  ContentView()
      .environmentObject(addFoodCoordinator)
  ```

  Inside `ContentView.onChange(of: addPath)`: set `coordinator.pendingPath = newPath` instead of the inline TODO above. `HomeView` reads `@EnvironmentObject var coordinator: AddFoodCoordinator` and presents the matching sheet.

- [ ] **Step 4: Update HomeView to react to coordinator**

  Add to HomeView:
  ```swift
  @EnvironmentObject private var addFoodCoordinator: AddFoodCoordinator

  // in .onChange(of: addFoodCoordinator.pendingPath):
  .onChange(of: addFoodCoordinator.pendingPath) { _, p in
      guard let p else { return }
      switch p {
      case .search:  showSearchSheet = true
      case .barcode: showBarcodeSheet = true
      case .quick:   showQuickAddSheet = true
      case .recipe:  showRecipeSheet = true
      }
      addFoodCoordinator.pendingPath = nil
  }
  ```
  (Adjust the `@State` flag names to match the existing HomeView naming for those sheets.)

- [ ] **Step 5: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Manual smoke-test**

  - Tabs switch correctly when tapped.
  - Centre `+` opens AddFoodActionSheet.
  - Picking each of the 4 paths routes to the corresponding existing flow.
  - Tab labels and active-tint look right.
  - 96pt padding doesn't clip content; tab bar sits above home indicator.

- [ ] **Step 7: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Components/CustomTabBar.swift \
          GabrielFuel/GabrielFuel/ContentView.swift \
          GabrielFuel/GabrielFuel/GabrielFuelApp.swift \
          GabrielFuel/GabrielFuel/Views/Home/HomeView.swift
  git commit -m "feat: action-centred CustomTabBar with AddFoodActionSheet routing"
  ```

---

# Stage 7 — Adaptive Mode V2

## Task 7.1: Create ForecastCardV2

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/Home/ForecastCard.swift` (for data API)
- Create: `GabrielFuel/GabrielFuel/Views/Home/ForecastCardV2.swift`

- [ ] **Step 1: Read the existing ForecastCard** to see what data it consumes (a `ForecastViewModel`? `WeeklyCheckin`? a precomputed forecast struct?). Mirror that API in V2.

- [ ] **Step 2: Write the V2**

  ```swift
  import SwiftUI
  import Charts

  struct ForecastCardV2: View {
      // Mirror the input shape of the existing ForecastCard
      let etaWeeks: Int
      let targetWeightKg: Double
      let currentRateKgPerWeek: Double
      let trendPoints: [WeightTrendPoint]   // existing struct in the project

      var body: some View {
          VStack(alignment: .leading, spacing: 12) {
              HStack {
                  Text("PROGNOSE")
                      .font(.appPill).tracking(1.5)
                      .foregroundStyle(Color.seaGlass)
                  Spacer()
              }

              HStack(alignment: .firstTextBaseline, spacing: 6) {
                  Text("\(etaWeeks)")
                      .font(.appNumericLg)
                      .foregroundStyle(Color.textPrimary)
                  Text("Wochen bis \(formatWeight(targetWeightKg))")
                      .font(.appBody)
                      .foregroundStyle(Color.textSecondary)
              }

              Chart(trendPoints) { p in
                  LineMark(
                      x: .value("Tag", p.date),
                      y: .value("kg", p.weight)
                  )
                  .foregroundStyle(Color.seaGlass)
                  .interpolationMethod(.catmullRom)
              }
              .chartYAxis { AxisMarks(position: .leading) }
              .chartXAxis(.hidden)
              .frame(height: 64)
              .overlay(alignment: .topTrailing) {
                  // Target reference line could go here in chart space too.
                  EmptyView()
              }

              Text("Aktuelle Rate: \(formatRate(currentRateKgPerWeek))")
                  .font(.appCaption)
                  .foregroundStyle(Color.textTertiary)
          }
          .padding(16)
          .background(
              RoundedRectangle(cornerRadius: 16, style: .continuous)
                  .fill(Color.bgSecondary)
                  .overlay(
                      RoundedRectangle(cornerRadius: 16, style: .continuous)
                          .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                  )
          )
      }

      private func formatWeight(_ kg: Double) -> String {
          String(format: "%.1f kg", kg)
      }
      private func formatRate(_ kgPerWeek: Double) -> String {
          let sign = kgPerWeek >= 0 ? "+" : ""
          return "\(sign)\(String(format: "%.2f", kgPerWeek)) kg/Woche"
      }
  }
  ```

- [ ] **Step 3: Replace existing ForecastCard call sites**

  ```bash
  grep -rn "ForecastCard(" GabrielFuel/GabrielFuel/Views --include="*.swift"
  ```
  Each call → `ForecastCardV2(...)` with mapped parameters.

- [ ] **Step 4: Delete the old file**

  ```bash
  git rm GabrielFuel/GabrielFuel/Views/Home/ForecastCard.swift
  ```

- [ ] **Step 5: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/ForecastCardV2.swift
  git add -u  # picks up the call-site changes + the deletion
  git commit -m "feat: ForecastCardV2 with hero ETA + Teal sparkline; remove V1"
  ```

---

## Task 7.2: Create WeeklyCheckinCardV2 with hero "moment-of-truth" treatment

**Files:**
- Read: `GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCard.swift`
- Create: `GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCardV2.swift`

- [ ] **Step 1: Read existing card** — note its inputs (suggestion struct, current rate, suggested new target, callbacks for apply/edit/skip)

- [ ] **Step 2: Write V2**

  ```swift
  import SwiftUI

  struct WeeklyCheckinCardV2: View {
      let suggestion: AdaptiveSuggestion          // existing struct (or its name)
      let onApply: () -> Void
      let onEdit:  () -> Void
      let onSkip:  () -> Void

      var body: some View {
          VStack(alignment: .leading, spacing: 14) {
              // Overline
              Text("WOCHEN-CHECK-IN")
                  .font(.appPill).tracking(1.5)
                  .foregroundStyle(Color.seaGlass)

              // Hero title
              Text("Empfehlung der Woche")
                  .font(.appHero)
                  .foregroundStyle(Color.textPrimary)

              // Forecast diff
              HStack(spacing: 12) {
                  rateBlock(
                      label: "Aktuell",
                      value: suggestion.currentRateKgPerWeek,
                      tint: Color.textTertiary
                  )
                  Image(systemName: "arrow.right")
                      .font(.system(size: 14, weight: .heavy))
                      .foregroundStyle(Color.textTertiary)
                  rateBlock(
                      label: "Mit neuem Ziel",
                      value: suggestion.suggestedRateKgPerWeek,
                      tint: Color.seaGlass
                  )
              }

              // Target value
              HStack(alignment: .firstTextBaseline) {
                  Text("\(suggestion.suggestedDailyKcal)")
                      .font(.appNumericLg)
                      .foregroundStyle(Color.textPrimary)
                      .contentTransition(.numericText())
                  Text("kcal/Tag")
                      .font(.appBody)
                      .foregroundStyle(Color.textSecondary)
              }

              // Actions
              VStack(spacing: 10) {
                  primaryButton(label: "Übernehmen", action: onApply)

                  HStack(spacing: 10) {
                      secondaryButton(label: "Bearbeiten", action: onEdit)
                      secondaryButton(label: "Diese Woche skippen", action: onSkip)
                  }
              }
              .padding(.top, 4)
          }
          .padding(20)
          .background(
              RoundedRectangle(cornerRadius: 20, style: .continuous)
                  .fill(Color.bgSecondary)
                  .overlay(
                      RoundedRectangle(cornerRadius: 20, style: .continuous)
                          .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                  )
          )
      }

      private func rateBlock(label: String, value: Double, tint: Color) -> some View {
          VStack(alignment: .leading, spacing: 2) {
              Text(label.uppercased())
                  .font(.appPill).tracking(0.4)
                  .foregroundStyle(Color.textTertiary)
              Text(formatRate(value))
                  .font(.appHeadline)
                  .foregroundStyle(tint)
          }
      }

      private func primaryButton(label: String, action: @escaping () -> Void) -> some View {
          Button(action: action) {
              Text(label)
                  .font(.appHeadline)
                  .frame(maxWidth: .infinity)
                  .padding(.vertical, 14)
                  .background(Color.seaGlass)
                  .foregroundStyle(.white)
                  .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
          }
          .shadow(color: Color.seaGlass.opacity(0.30), radius: 14, y: 6)
          .buttonStyle(.plain)
      }

      private func secondaryButton(label: String, action: @escaping () -> Void) -> some View {
          Button(action: action) {
              Text(label)
                  .font(.appCaption)
                  .frame(maxWidth: .infinity)
                  .padding(.vertical, 10)
                  .foregroundStyle(Color.textSecondary)
                  .overlay(
                      RoundedRectangle(cornerRadius: 10, style: .continuous)
                          .strokeBorder(Color.themeBorder, lineWidth: 0.5)
                  )
          }
          .buttonStyle(.plain)
      }

      private func formatRate(_ v: Double) -> String {
          let sign = v >= 0 ? "+" : ""
          return "\(sign)\(String(format: "%.2f", v)) kg/Wo"
      }
  }
  ```

- [ ] **Step 3: Replace existing WeeklyCheckinCard call sites**

- [ ] **Step 4: Delete the old file**

  ```bash
  git rm GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCard.swift
  ```

- [ ] **Step 5: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCardV2.swift
  git add -u
  git commit -m "feat: WeeklyCheckinCardV2 with hero moment-of-truth treatment"
  ```

---

## Task 7.3: ConfidenceGate "gathering data" quiet state

When the algorithm refuses to suggest (insufficient data), render a quiet sage-olive card explaining what's still needed.

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Home/HomeView.swift`

- [ ] **Step 1: Locate the conditional**

  Find the place in HomeView where `WeeklyCheckinCardV2` is conditionally rendered. The other branch — when no suggestion is available because confidence is too low — currently renders nothing (or a simple message). Replace with:

  ```swift
  if let suggestion = weeklyCheckinSuggestion {
      WeeklyCheckinCardV2(suggestion: suggestion, onApply: ..., onEdit: ..., onSkip: ...)
  } else if isCheckinDayAndAdaptiveActive {
      ConfidenceGateCard(
          missingWeighings: gateInfo.missingWeighings,
          missingLogDays: gateInfo.missingLogDays
      )
  }
  ```

  Where `ConfidenceGateCard` is a small inline view:

  ```swift
  struct ConfidenceGateCard: View {
      let missingWeighings: Int
      let missingLogDays: Int

      var body: some View {
          let tint = MealType.snack.pair.bg  // sage olive
          VStack(alignment: .leading, spacing: 8) {
              Text("WOCHEN-CHECK-IN")
                  .font(.appPill).tracking(1.5)
                  .foregroundStyle(Color.seaGlass)
              Text("Daten reichen diese Woche nicht")
                  .font(.appHeadline)
                  .foregroundStyle(Color.textPrimary)
              Text(detailText)
                  .font(.appBody)
                  .foregroundStyle(Color.textSecondary)
          }
          .padding(16)
          .background(
              RoundedRectangle(cornerRadius: 16, style: .continuous)
                  .fill(
                      LinearGradient(
                          colors: [tint.opacity(0.16), tint.opacity(0.08)],
                          startPoint: .top, endPoint: .bottom
                      )
                  )
                  .overlay(
                      RoundedRectangle(cornerRadius: 16, style: .continuous)
                          .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                  )
          )
      }

      private var detailText: String {
          var parts: [String] = []
          if missingWeighings > 0 { parts.append("\(missingWeighings) Wiegung\(missingWeighings == 1 ? "" : "en") fehlt noch") }
          if missingLogDays > 0   { parts.append("\(missingLogDays) Log-Tag\(missingLogDays == 1 ? "" : "e") fehlen") }
          return parts.isEmpty ? "Wir warten auf mehr Daten." : parts.joined(separator: " · ")
      }
  }
  ```

- [ ] **Step 2: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Views/Home/HomeView.swift
  git commit -m "feat(adaptive): ConfidenceGate quiet 'gathering data' card"
  ```

---

# Stage 8 — App Icon

## Task 8.1: Replace the placeholder icon

**Files:**
- Replace: `GabrielFuel/GabrielFuel/Assets.xcassets/AppIcon.appiconset/AppIcon.png`

- [ ] **Step 1: Design the icon (separate creative task)**

  Spec: 1024×1024 PNG, no transparency. Sea Glass Teal background (`#0E9F8A` → light gradient down to `#1FB89F`). Foreground glyph: a stylized fork-and-leaf monogram in white at ~50% canvas size. Hairline border at the radius edge.

  If no design tool is available or no good direction emerges within 1 day of work, fall back to the simple **Letter-Tile placeholder**:
  - Sea Glass Teal duotone background
  - White SF Pro Rounded Heavy "F" centered
  - Slight inner shadow for depth

  Either option produces a 1024×1024 PNG named `AppIcon.png`.

- [ ] **Step 2: Replace the asset file**

  ```bash
  cp /path/to/new/AppIcon.png GabrielFuel/GabrielFuel/Assets.xcassets/AppIcon.appiconset/AppIcon.png
  ```

- [ ] **Step 3: Build**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`. Open simulator, verify icon shows on home screen.

- [ ] **Step 4: Commit**
  ```bash
  git add GabrielFuel/GabrielFuel/Assets.xcassets/AppIcon.appiconset/AppIcon.png
  git commit -m "feat: app icon in Sea Glass Teal"
  ```

---

# Stage 9 — Final anti-pattern audit

## Task 9.1: Grep + replace any remaining anti-patterns

**Files:** All `.swift` files under `GabrielFuel/GabrielFuel/`

- [ ] **Step 1: Inline hex sweep**

  ```bash
  grep -rn "Color(hex:" GabrielFuel/GabrielFuel --include="*.swift" | grep -v "DesignSystem/"
  ```
  Expected: empty output. If matches remain, replace each with the appropriate token (`Color.seaGlass`, `Macro.<x>.pair.fg`, etc.). If a match is unfixable (e.g. dynamic hex from data), evaluate if it's needed at all.

- [ ] **Step 2: Pro Text font sweep**

  ```bash
  grep -rn "\.font(\.headline\|\.font(\.title\|\.font(\.body\|\.font(\.subheadline\|\.font(\.caption" GabrielFuel/GabrielFuel/Views --include="*.swift"
  ```
  Replace each with the closest `app*` token: `appHeadline`, `appTitle`, `appBody`, `appPill` (for caption-like overlines), `appCaption`.

- [ ] **Step 3: Default nav-title sweep**

  ```bash
  grep -rn "navigationTitle(" GabrielFuel/GabrielFuel/Views --include="*.swift"
  grep -rn "navigationBarTitleDisplayMode(.large)" GabrielFuel/GabrielFuel/Views --include="*.swift"
  ```
  Replace any `.large` nav titles with hero-header pattern; convert remaining `.navigationTitle("X")` → `.navigationBarTitleDisplayMode(.inline)` with empty title (the hero header carries the name now).

- [ ] **Step 4: Color.gray border sweep**

  ```bash
  grep -rn "Color\.gray\.opacity" GabrielFuel/GabrielFuel/Views --include="*.swift"
  ```
  Replace with `Color.themeBorder` or `Color.white.opacity(0.06)` (hairline-on-tint), per context.

- [ ] **Step 5: Build + Test**

  Run BUILD. Expected: `** BUILD SUCCEEDED **`.
  Run TEST. Expected: 55 tests pass.

- [ ] **Step 6: Commit**
  ```bash
  git add -u
  git commit -m "refactor: final anti-pattern audit — eliminate inline hex, system fonts, .large nav titles"
  ```

---

## Task 9.2: Manual end-to-end smoke-test

The app boots, all primary flows work. This is the "success criteria" gate from the spec.

- [ ] **Step 1: Fresh-install simulator boot**

  Delete the app from the iPhone 17 simulator. Reinstall (Cmd+R in Xcode). Verify:
  - Onboarding flow runs in new design language
  - All 4 logging paths work (Search, Barcode, Quick, Recipe) via the centre `+` button
  - Home shows hero header + ring + macro strip + meal slots in palette colors
  - Stats: charts render in correct palette, time-range picker is `SelectionSheet`
  - Food DB: hero header + SearchField + FoodThumbnail rows
  - Settings: Letter-Tile icons in Teal, sub-sheets use `ConfirmSheet`/`SelectionSheet`
  - Adaptive mode: ForecastCardV2 shows ETA + sparkline; WeeklyCheckinCardV2 displays the moment-of-truth treatment when a suggestion exists; ConfidenceGate quiet card when no suggestion
  - Log entry deletion still syncs to HealthKit (verify via Apple Health app on a device — or skip this on simulator)
  - No iOS-system-grey alert anywhere
  - No `.large` nav title anywhere
  - Active tab is `seaGlass`-tinted; centre `+` button has Teal glow

- [ ] **Step 2: If anything broken, fix in a follow-up commit**

  Don't bundle bugfixes into the audit commit; one commit per fix.

- [ ] **Step 3: Final commit**

  Either no changes (clean smoke-test) or:
  ```bash
  git add -u
  git commit -m "fix: <specific issue found in smoke test>"
  ```

---

## Self-Review

**1. Spec coverage (skim spec sections, point to a task for each):**

- §1 Goal — covered by overall plan ✓
- §2 Scope — covered, no out-of-scope tasks crept in ✓
- §3 Brand & Semantic Color — Task 0.2 ✓
- §4 Two-Track Categorical Palette — Tasks 0.4 (palettes), 1.4 (Meal use), 1.2 + 2.2 + 2.3 (Macro use) ✓
- §5 Typography — Task 0.2 ports the font tokens; Tasks 1.6 / 2.x / 3.x / 4.x apply them ✓
- §6 Geometry — implicit in component code (radii, padding); no dedicated task because it's not a separable artifact ✓
- §7.1 Direct ports — Task 0.3 ✓
- §7.2 Domain renames — Tasks 0.4–0.6 ✓
- §7.3 New components (CalorieRingHero, MacroStatStrip, AddFoodActionSheet) — Tasks 1.1, 1.2, 6.1 ✓
- §7.4 Adaptive-mode upgrades — Tasks 7.1–7.3 ✓
- §8 Patterns — Task 6.2 (custom tab bar), Task 5.1 (sheet-as-alert), Tasks 1.3+2.1+3.1+4.1 (centered hero header), Task 4.4 (soft permission), Task 9.1 (anti-pattern audit) ✓
- §9 Staging — 9 stages mirrored in plan ✓
- §10 Success criteria — Task 9.2 manual smoke test ✓
- §11 Risks — mitigations are baked into staging order; no separate task ✓

No gaps.

**2. Placeholder scan:** Searched for "TBD", "TODO", "implement later". One TODO appears inline in Task 6.2 step 3 to describe the coordinator routing, but it is followed by the explicit implementation (`AddFoodCoordinator` ObservableObject with code). That comment serves as guidance, not a placeholder. Acceptable.

**3. Type consistency:**
- `MealType` (existing, in `Models/LogEntry.swift`) is used everywhere. ✓
- `Macro` (new, in `MacroPalette.swift`) is used in MacroPalette, MacroPill, MacroStatStrip, MacroBarView, MacroTrendView, EditLogEntrySheet, LogRecipeSheet, FoodItemDetailView. ✓
- `Pair` is defined in `MealPalette.swift` (Task 0.4) and used by both `MealType.pair` and `Macro.pair`. ✓
- `AddFoodPath` enum used in `AddFoodActionSheet`, `ContentView`, and `AddFoodCoordinator`. ✓
- `AdaptiveSuggestion` referenced in WeeklyCheckinCardV2 (Task 7.2) — assumed to be the existing struct in the project (the file is read in Task 7.2 step 1 to confirm exact shape; if the field names differ, V2 maps accordingly). ✓
- `WeightTrendPoint` referenced in ForecastCardV2 — same assumption with verification step. ✓

No naming inconsistencies found.

---

## Execution Handoff

Plan complete and saved to [`docs/superpowers/plans/2026-05-10-design-system-port.md`](2026-05-10-design-system-port.md). Two execution options:

**1. Subagent-Driven (recommended)** — fresh subagent per task, review between tasks, fast iteration. Best for this plan because each task is small and well-scoped; parallelism within a stage isn't possible (linear deps within stages, but stages can pause/resume).

**2. Inline Execution** — execute tasks in this session using `executing-plans`, batch execution with checkpoints for review. Slower, single context.

**Which approach?**
