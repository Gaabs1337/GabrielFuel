# GabrielFuel × GabrielLift — Design System Port

**Date:** 2026-05-10
**Project:** GabrielFuel (iOS Calorie Tracker)
**Type:** Design-system reskin + UX-pattern port
**Source system:** GabrielLift (sister app, same author) — see `/Users/gabs/GabrielLift/docs/DESIGN.md`
**Estimated effort:** 25–35 hours across 9 staged commits
**UX risk:** Medium — large blast radius (every view touched), but mostly visual; logic untouched

---

## 1. Goal

Port GabrielLift's premium SwiftUI design system to GabrielFuel — including tokens, components, patterns, and discipline rules — and re-skin every existing view. Brand color shifts from GabrielLift's amber to **Sea Glass Teal** so the two apps feel like a coherent family rather than duplicates.

The existing GabrielFuel feature set (Phase 1 MVP + Phase 2 adaptive algorithm + V1 extensions) is unchanged in behavior. Only chrome, typography, color, and a small set of new UX patterns are introduced.

---

## 2. Scope

**In scope:**
- Full token port (colors, typography, geometry, spacing) into `GabrielFuel/DesignSystem/`
- Core component port from GabrielLift: `AppTheme`, `ConfirmSheet`, `SelectionSheet`, `SearchField`, `EmptyStateView`, `.premiumCard()`
- Domain rename + adapt: `ExercisePalette` → `MealPalette` + `MacroPalette`; `MusclePill` → `MealPill` + `MacroPill`; `ExerciseThumbnail` → `FoodThumbnail`
- Three new components specific to GabrielFuel: `CalorieRingHero`, `MacroStatStrip`, `AddFoodActionSheet`
- Two visual upgrades for adaptive-mode surfaces: `ForecastCardV2`, `WeeklyCheckinCardV2`
- Custom action-centred tab bar replacing default `TabView` in `ContentView.swift`
- Anti-pattern audit: every `.alert` → `ConfirmSheet`; every `Picker(.menu)` → `SelectionSheet`; every `.searchable` → `SearchField`; no iOS `.large` nav titles; no hardcoded `Color.gray` / `Color.orange` / `.font(.headline)`
- App icon redesign (1024×1024) in Sea Glass Teal language

**Explicitly out of scope:**
- Feature changes (no new logging paths, no algorithm changes, no new tabs)
- iPad / Apple Watch / Widgets / iCloud / Mehrsprachigkeit / AI food scanner / IF tracker (per README — confirmed unchanged)
- Resume-pill / minimisable-overlay pattern from GabrielLift — GabrielFuel has no long-running flows that warrant it (food-add is short, adaptive check-in is a moment, not a session). Reserve as a Phase 3 addition if a multi-item meal-builder is later introduced.
- Localization beyond German
- New tests — visual changes don't break existing 52 unit tests; no UI tests exist to maintain

---

## 3. Brand & Semantic Color System

All colors are adaptive `(lightHex, darkHex)` pairs. Defined as tokens; never used inline as `Color(hex:)`.

### 3.1 Brand

| Token | Light | Dark | Reserved for |
|---|---|---|---|
| `seaGlass` | `#0E9F8A` | `#3FCBAE` | Primary CTAs · aktiver Tab · "Apply Adjustment" · Goal-hit-States · CalorieRing 0–100% · Brand-Schatten |
| `seaGlassDim` | `seaGlass × 12% opacity` | — | Hinter teal-bordered Chips · "applied"-States |

**Brand discipline rules** (mirrors GabrielLift's amber discipline):
- Use for: primary buttons, completion fill, PR/streak/goal-hit chips, the active tab, chevrons that point toward an action, currently-selected pill chips, "Apply Adjustment" CTA on weekly check-in, ring 0–100% fill.
- **Never** use for: macro labels, meal labels, neutral icons, body copy emphasis, "info" content. There are dedicated palettes for those.

### 3.2 Semantic

| Token | Light | Dark | Use |
|---|---|---|---|
| `warningRed` | `#E04B5C` | `#F26B7A` | Über Goal · Validation-Errors · destructive labels · Ring fill at >100% |
| `healthKitRed` | `#FB2D54` | `#FB2D54` | **Only** Apple-Health-Surfaces (Sync-Toggle, "from Health" badges, HK auth screens) — direct port from GabrielLift |

**Why no separate Success Green:** Brand-Teal at full saturation IS the achievement signal. Combined with trophy chip, ring fill, and a subtle scale-pulse on goal-hit moments, this gives the brand semantic weight. A separate green would dilute it.

### 3.3 Surface & Text (direct port from GabrielLift `AppTheme.swift`)

```swift
Color.bgPrimary        // Screen bg. Pure white in light, near-black in dark.
Color.bgSecondary      // Cards, sheets, neutral chips.
Color.bgTertiary       // Inset inputs.
Color.themeBorder      // Hairline border when not using white-opacity trick.

Color.textPrimary      // Display copy
Color.textSecondary    // Body copy
Color.textTertiary     // Captions, placeholder, muted icons
```

---

## 4. Two-Track Categorical Palette

GabrielFuel has two independent domain axes that benefit from color: **meals** (when a thing was eaten) and **macros** (what's in it). Treating them with one palette either bores meals (if macros win) or starves macros (if meals win). The 10/10 answer is two separate palettes with clearly different roles.

### 4.1 Meal Palette — chrome (atmospheric, peripheral nav)

File: `MealPalette.swift`. Extends the existing `MealType` enum (defined in `Models/LogEntry.swift` with cases `breakfast / lunch / dinner / snack`) with a `Pair(bg, fg)` accessor. Used in `MealSlotView` background tint, `MealPill`, day-segment breakdowns. Tones evoke time-of-day:

| `MealType` case | Display name | Light bg | Dark bg | Mood |
|---|---|---|---|---|
| `.breakfast` | Frühstück | `#E08A6F` | `#EFA38A` | Coral cream — Sunrise |
| `.lunch` | Mittagessen | `#B89968` | `#D1B583` | Warm sand — Noon |
| `.dinner` | Abendessen | `#5E6A8E` | `#8090B0` | Dusky indigo — Twilight |
| `.snack` | Snacks | `#7B8048` | `#9DA565` | Sage olive — Neutral |

This replaces the current inline color mapping in `MealSlotView.swift` (`Color(hex: "#FFB830")` etc. — an anti-pattern instance, not a token).

`fg` values are the same hue at higher contrast for legible label text. Calibrated for AA contrast against `bgPrimary` in both modes during implementation.

### 4.2 Macro Palette — data viz (deep, food-coded, ubiquitous)

File: `MacroPalette.swift`. Three pairs that travel everywhere macros surface (StatStrip cells, MacroBarView, Macro-Trend chart lines, edit-sheet field accents, food-detail chips):

| Macro | Light | Dark | Coding |
|---|---|---|---|
| Protein | `#8B3A4F` | `#B85F75` | Burgundy (red wine, beef) |
| Carbs | `#C29032` | `#DBAA52` | Saffron gold (bread, grain) — distinct from GabrielLift's brighter amber |
| Fat | `#6B3F6E` | `#9367A0` | Aubergine plum (avocado, eggplant) |

Fiber is **not** in the palette (kept as a derived/neutral data point — adding a fourth macro hue dilutes the system; fiber is not a primary tracking axis in GabrielFuel).

### 4.3 Conflict avoidance

Both palettes strictly avoid:
- **Teal family** — preserves brand
- **Red family** — preserves warning semantic
- **Each other's hue ranges** — Meal Palette skews soft/atmospheric, Macro Palette skews deep/saturated, no hue overlap

Hex values are anchors. Final calibration against AA contrast happens in implementation (Stage 0).

---

## 5. Typography

Direct port from GabrielLift `AppTheme.swift`. SF Pro Rounded across the board:

```swift
Font.appHero        // 34pt heavy   — onboarding heroes, page heroes
Font.appTitle       // 22pt heavy   — sheet titles
Font.appHeadline    // 17pt bold    — card titles
Font.appBody        // 15pt medium  — body copy
Font.appNumericLg   // 28pt heavy mono — calorie ring center, big stat digits
Font.appNumericSm   // 13pt semibold mono — macro stat strip values
Font.appPill        // 11pt heavy   — overlines, MealPill/MacroPill labels
Font.appCaption     // 12pt medium  — caption helper text
```

**Tracking discipline:** `appPill` always pairs with `.tracking(0.4)` to `.tracking(1.5)`. Wider tracking = higher in hierarchy (1.5 = page overline, 0.4 = inline chip). All-caps labels are **only** drawn with `appPill`.

---

## 6. Geometry

Direct port. Corner radii: 10 (inputs/chips), 14 (cards), 16 (`.premiumCard()`), 18–24 (hero blocks, ConfirmSheet). All `.continuous` style. Stroke widths: 0.5pt hairline, 1pt active/focus.

Standard horizontal padding 16pt outer, 14pt inside cards, 12pt chip-internal. Vertical rhythm 8/10/12/14/18/24.

Tab-bar reserve: 96pt (matches GabrielLift; needed for the centered action button).

---

## 7. Components

### 7.1 Direct ports (1:1 from `GabrielLift/DesignSystem/`)

| File | Purpose |
|---|---|
| `AppTheme.swift` | Color & font tokens, `.premiumCard()` modifier (rebrand `amber` → `seaGlass`, keep file structure) |
| `ConfirmSheet.swift` | Bottom-sheet replacement for `.alert` and `.confirmationDialog` |
| `SelectionSheet.swift` | Generic single-select bottom sheet (replaces `Picker(.menu)`) |
| `SearchField.swift` | Capsule input with heavy-rounded glyph + clear-X (replaces `.searchable`) |
| `EmptyStateView.swift` | Hero badge + title + body + optional CTA |

### 7.2 Domain renames + adaptations

**`MealPalette.swift`** (split from `ExercisePalette.swift`):
```swift
// MealType enum already exists in Models/LogEntry.swift
extension MealType { var pair: Pair { ... } }
```

**`MacroPalette.swift`** (new sibling):
```swift
enum Macro { case protein, carbs, fat }
extension Macro { var pair: Pair { ... } }
```

**`MealPill.swift`** + **`MacroPill.swift`** (split from `MusclePill.swift`):
```swift
MealPill(meal: .breakfast)
MacroPill(macro: .protein)
// Both support `compact: Bool` for tight contexts
```

**`FoodThumbnail.swift`** (adapted from `ExerciseThumbnail.swift`):
- Same shape: square category thumbnail with duotone gradient + bold rounded letter + SF Symbol watermark + hairline inset
- Letter derivation: filters out generic food stop-words ("Bio", "Eco", brand prefixes) — same approach as GabrielLift's equipment stop-words
- Tint source: when shown in a meal-context list (e.g. inside `MealSlotView`), use `MealPalette.pair(for: mealSlot).bg`. When shown context-free (e.g. food DB list), use a neutral grey from `bgTertiary`.
- Equipment SF-Symbol watermark → food-related: `fork.knife`, `cup.and.saucer.fill`, `carrot.fill`, etc.

### 7.3 New components

**`CalorieRingHero.swift`** — small iconic ring on Home (radius ~80pt vs. current full-width):
- Fill `seaGlass` from 0 to 100% of daily goal
- Fill `warningRed` once over 100%
- Hairline inset stroke 0.5pt `Color.white.opacity(0.10)` on the ring track
- Center: `appNumericLg` calorie value, `appPill` "kcal" label below
- Soft accent shadow `.shadow(color: seaGlass.opacity(0.20), radius: 12, y: 4)` when ≤100%; switches to `warningRed.opacity(0.20)` when over

**`MacroStatStrip.swift`** — 3-cell strip below the ring:
- Three uniform cells (Protein / Carbs / Fat), each:
  - bg = `Macro.pair.bg.opacity(0.08)` (subtle tint)
  - value digit (`appNumericLg`) in `Macro.pair.fg`
  - label (`appPill .tracking(0.6)`) in `textTertiary`
- Hairline 0.5pt `themeBorder` dividers between cells
- Wraps in 18pt-radius `bgSecondary` card with hairline white-opacity-6% inset stroke (matches GabrielLift's stat-strip pattern)

**`AddFoodActionSheet.swift`** — bottom-sheet opened by center tab-button:
- 4 large action cards stacked vertically, each ~64pt tall:
  - **Suche** — `magnifyingglass`, label "Lebensmittel suchen"
  - **Barcode** — `barcode.viewfinder`, label "Barcode scannen"
  - **Quick** — `bolt.fill`, label "Nur Kalorien"
  - **Rezept** — `book.fill`, label "Rezept loggen"
- Each card uses `.premiumCard()` chrome with a small leading icon-tile (uses `MealPalette.snack.bg` tonal pair for visual variety, not category meaning)
- Tapping a card dismisses the sheet and presents the corresponding existing flow (`AddFoodSheet` modes / `LogRecipeSheet`)
- Pattern family: matches `ConfirmSheet` and `SelectionSheet` chrome

### 7.4 Adaptive-mode visual upgrades

**`ForecastCardV2.swift`** — replaces existing `ForecastCard`:
- Hero ETA stat (`appNumericLg`): "12 Wochen bis 75 kg"
- Below: sparkline of weight trend in `seaGlass`, with target-weight horizontal dashed line in `textTertiary`
- Subtitle (`appBody` `textSecondary`): "Aktuelle Rate: −0.34 kg/Woche"
- `.premiumCard()` chrome

**`WeeklyCheckinCardV2.swift`** — replaces existing `WeeklyCheckinCard`:
- Screen-spanning hero card (full-width, distinct from list rows)
- Overline (`appPill .tracking(1.5)` `seaGlass`): "WOCHEN-CHECK-IN"
- Title (`appHero`): "Empfehlung der Woche"
- Body: forecast diff visualization (current rate → suggested rate) + suggested target value
- Three actions:
  - **Apply** — primary CTA, `seaGlass` fill with glow shadow
  - **Edit** — neutral, opens inline editor for the suggested number
  - **Skip diese Woche** — `.role(.destructive)`-styled but neutral grey (skip is informational, not destructive)

ConfidenceGate "gathering data" state: when the algorithm refuses to suggest, show a quiet card with sage-olive (`MealPalette.snack.bg`) tint, `appBody` "Daten reichen diese Woche nicht — wir warten auf X Wiegungen / Y Log-Tage."

---

## 8. Patterns

### 8.1 Action-centred tab bar (custom, replaces default `TabView`)

`ContentView.swift` currently uses `TabView` with `.tint(.orange)` and 4 default tabs. Replace with a custom `CustomTabBar.swift`:

- 4 side tabs: Heute · Statistiken · Lebensmittel · Einstellungen (icon + label, Strong-style)
- 1 center action button: large `seaGlass`-filled circle with `plus` icon, sitting prominently in the bar
- Center button → presents `AddFoodActionSheet`
- Active-tab tint: `seaGlass`; inactive: `textTertiary`
- Safe-area-inset handling for home indicator (96pt reserve)

This is the single largest UX-pattern import from GabrielLift and the change a user would notice first.

### 8.2 Sheet-as-alert (universal)

Every `.alert(...)` and `.confirmationDialog(...)` in the codebase replaced with a `.sheet { ConfirmSheet(...) }`. No iOS system-grey surfaces appear from inside the app.

### 8.3 Centered hero header per tab

Every primary tab opens with:
```swift
VStack(spacing: 4) {
    Text("HEUTE")
        .font(.appPill).tracking(1.5).foregroundStyle(Color.seaGlass)
    Text("Tagesübersicht")
        .font(.appHero).foregroundStyle(Color.textPrimary)
}
.frame(maxWidth: .infinity).padding(.vertical, 12)
```

Never iOS `.navigationTitle(...)` with `.large` style. For tabs that need edge controls (e.g. day-nav arrows on Home), wrap in `ZStack` with centered title and overlaid `HStack` of controls; use `.allowsHitTesting(false)` on the title.

### 8.4 Soft permission prompts

Before any iOS authorization dialog (HealthKit, Camera/Barcode, Notifications), show an in-app `ConfirmSheet` with rationale, **then** call the system request. Audit existing `OnboardingFlow` — current flow is custom but should be re-validated against this rule and adjusted where needed.

### 8.5 HealthKit delete-sync (existing — keep)

Already implemented in commit `4ceda41`. Stays.

### 8.6 Anti-pattern audit (Stage 9)

Replace, throughout the codebase:
- `Color(hex: "FF9A3C")` or any inline hex → token from `AppTheme`
- `.font(.headline)` (Pro Text default) → `.font(.appHeadline)` (Pro Rounded)
- `Picker(...)` (system menu) → `SelectionSheet(...)`
- `.alert(...)` → `.sheet { ConfirmSheet(...) }`
- `.searchable(...)` → `SearchField(text: $q)`
- `Color.gray.opacity(...)` for borders → `Color.white.opacity(0.06)` (hairline-on-tint) or `Color.themeBorder`
- Solid `tint.opacity(0.10)` fills → vertical gradient `[tint × 0.20, tint × 0.10]`
- Default `.large` navigation title → centered hero header

---

## 9. Staging

Nine PR-fähige Schritte. Each builds on the previous; tests stay green throughout (52 unit tests; no UI tests to break).

| Stage | Inhalt | Risiko | Files touched |
|---|---|---|---|
| **0** | DesignSystem-Folder-Import + Token-Rebrand | Low — isolated | `DesignSystem/*` (new) |
| **1** | Home-Tab reskin: Hero-Header, `CalorieRingHero` + `MacroStatStrip`, `MealSlotView` mit Meal-Palette, sub-cards visual upgrade | Medium — Home is dense | `Views/Home/*` |
| **2** | Stats-Tab: Charts in Macro-Palette, dashed Teal goal-line, AddWeightSheet als ConfirmSheet | Low | `Views/Stats/*` |
| **3** | Food DB-Tab: Hero-Header, `SearchField`, FoodItemDetail mit Macro-Chips, RecipeBuilder mit `SelectionSheet` | Low | `Views/FoodDatabase/*` |
| **4** | Settings + Onboarding visual update; Letter-Tile-Icons in Teal | Low | `Views/Settings/*` |
| **5** | Sheet-Pattern-Audit: alle `.alert` → `ConfirmSheet`, alle `Picker(.menu)` → `SelectionSheet`, alle `.searchable` → `SearchField` | Low | App-wide |
| **6** | Custom Tab Bar (`CustomTabBar.swift`) + `AddFoodActionSheet` | Medium — neue Navigation | `ContentView.swift`, `Views/Components/*` (new) |
| **7** | Adaptive Mode upgrade: `ForecastCardV2`, `WeeklyCheckinCardV2`, ConfidenceGate "gathering data" state, `AllAdjustmentsView` visual upgrade to new card chrome | Medium — flagship UI | `Views/Home/ForecastCard.swift`, `Views/Home/WeeklyCheckinCard.swift`, `Views/Stats/AllAdjustmentsView.swift` |
| **8** | App-Icon (1024×1024 PNG, Sea Glass Teal background, food-coded glyph) | Low | `Assets.xcassets/AppIcon.appiconset/` |
| **9** | Anti-pattern audit (grep + replace pass) | Low | App-wide cleanup |

Each stage compiles, runs, and visibly improves the app on its own — no half-converted "looks broken until stage X" intermediate states.

---

## 10. Success criteria

The port is done when:
1. Every screen in the app uses tokens from `DesignSystem/`; zero inline `Color(hex:)` or `.font(.headline)`.
2. Default iOS chrome (system alerts, system pickers, `.searchable`, `.large` nav titles, default `TabView`) is gone.
3. Sea Glass Teal appears only on action surfaces; meal contexts use Meal Palette; macro contexts use Macro Palette.
4. The app icon, splash, and primary-tab headers form a recognizable family with GabrielLift while being obviously its own product.
5. All 52 unit tests still pass.
6. App boots, all primary flows still work (log food via 4 paths, view stats, edit/delete entries, weekly check-in, water tracking, recipes, HealthKit sync).

---

## 11. Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Color contrast (esp. dark mode, esp. Macro Palette) fails AA | Medium | Stage 0 calibrates each pair against AA targets before downstream stages depend on them |
| Custom tab bar breaks deep links / state restoration that `TabView` handled implicitly | Low–Medium | Stage 6 tested manually for tab-switch state preservation; SwiftData query-driven views are stateless across tab switches |
| `WeeklyCheckinCardV2` over-designed and slows down what should be a fast confirmation moment | Medium | Stage 7 measured against "user can apply suggestion in ≤2 taps from app open" |
| App-icon design drifts into "logo design project" rather than 1-day deliverable | Low | Stage 8 timeboxed; if no good direction found in a day, ship a simple Teal-letter-tile placeholder |

---

## 12. References

- Source design system: `/Users/gabs/GabrielLift/docs/DESIGN.md` (full tokens, components, patterns, anti-patterns documented there)
- Source code: `/Users/gabs/GabrielLift/GabrielLift/DesignSystem/`
- GabrielFuel current state: README.md, NEXT_STEPS.md
- Phase 2 design (untouched, referenced for adaptive-mode surfaces): `docs/superpowers/specs/2026-05-04-adaptive-algorithm-design.md`
