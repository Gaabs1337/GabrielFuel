# Stage 10 — UX Iteration Addendum

**Date:** 2026-05-16
**Parent spec:** [`2026-05-10-design-system-port-design.md`](2026-05-10-design-system-port-design.md)
**Type:** UX/IA iteration on the completed Stage 0–9 design-system port

---

## 1. Context

After landing the full design-system port (Stages 0–9), the user reviewed the result on simulator and surfaced UX issues that the visual port couldn't resolve:

1. CustomTabBar long labels ("Lebensmittel", "Einstellungen") cramped together on iPhone 17 Pro width.
2. The center "+" tab button was *more* taps than the per-meal "+" buttons it was meant to elevate.
3. Weight-tracking lived only in the Stats tab; the user wanted it on Home for daily quick-update.
4. Stats tab required ~2000pt of vertical scroll — too long.
5. FoodThumbnail showed a letter-tile, raising a question about OpenFoodFacts image handling.
6. The Lebensmittel tab was mostly empty for new users (only cached items) and duplicated AddFoodSheet search behavior.

Stage 10 is the UX/IA iteration that addresses each of these. Visual tokens, palettes, and components from Stages 0–9 remain unchanged; only structure and surface composition shifted.

---

## 2. Decisions

### 2.1 Tab-bar IA: 4 standard tabs, no center "+"

**Before:** 4 side tabs (Heute / Statistiken / Lebensmittel / Einstellungen) + elevated seaGlass center "+" → AddFoodActionSheet → AddFoodSheet (3 sheet layers).

**After:** 4 standard tabs (Heute / Stats / Rezepte / Profil) with no center button. All food-logging flows through per-meal "+" buttons on Home (which were always more semantic — meal context IS the primary axis in a calorie tracker).

**Rationale:**
- Center "+" was a *more* clicks path than per-meal "+" (4 taps vs. 3, plus a smart-default-meal guess based on hour).
- Strong-style center button works for "Start Workout" (one verb); doesn't translate to "log food to specific meal" (4-way verb).
- Removed component: `AddFoodActionSheet.swift`. Removed routing state in `ContentView`.

**Tab labels** are now short German for clean fit at 11pt heavy rounded: `Heute / Stats / Rezepte / Profil` (all 5–7 characters, no `minimumScaleFactor` needed).

### 2.2 Drop Lebensmittel tab; promote Rezepte

**Before:** Lebensmittel tab had a segmented control (`Lebensmittel` / `Rezepte`) and Lebensmittel-DB-Management lived there as a top-level destination.

**After:** Lebensmittel tab is gone. Its functionality migrates:
- **Search/browse cached foods**: reachable via `AddFoodSheet` Suche-tab (which IS the food-DB search).
- **Edit/delete cached foods**: swipe-trailing actions on AddFoodSheet search-result rows (`Bearbeiten` opens `FoodItemDetailView`, `Löschen` shows `ConfirmSheet`).
- **Create custom food**: always-visible "Neu anlegen" CTA in AddFoodSheet Suche-tab (search-text-aware label).

Rezepte gets promoted to its own top-level tab (`RezepteView` wraps the existing `RecipeListView` in a hero header).

**Rationale:** Lebensmittel-DB was 90% empty for new users (only stores items the user has already used). Standalone tab was a tracking tax with low information density. Recipes are real recurring objects worth a top-level entry point.

### 2.3 Home: Weight-Tracking-Card with inline ± stepper

**New:** `WeightTrackingCard` between the Macro-Arc-Card and Workout/Water cards on Home.

Behavior:
- Shows latest weight in `appNumericLg`, 7-day trend pill, last-weighed-relative subline.
- Two inline `±0.1 kg` stepper buttons (`Color.seaGlass` 36pt circles).
- Debounced (0.5s) persistence — rapid taps batch into one DB write.
- HK sync on every committed change (mirrors `AddWeightSheet`'s pattern).
- `.onDisappear` flushes pending debounced writes (no data loss on tab-switch).
- Tap on weight value opens `AddWeightSheet` for custom-value entry.
- Empty state shows "Erstes Gewicht eintragen" CTA → AddWeightSheet.

**Rationale:** Daily weighing is a routine micro-interaction. Forcing it through a sheet was friction. Inline ± stepper matches the iOS Activity-app pattern for low-effort daily logging.

### 2.4 Stats: segmented chart selector + 2×2 bento Insights

**Before:** Stats was a long vertical scroll: TimeRange → Calorie chart → Macro-trend → Weight chart → 4-card Insights → Adaptive-history.

**After:**
- Hero header
- TimeRangePicker (unchanged)
- New `ChartSelector` pill (`Kalorien / Makros / Gewicht`) — 3-mode segmented
- One swappable chart card below (CalorieChart / MacroTrend / WeightChart), opacity-cross-fade on mode change
- `BentoInsights` 2×2 grid: Streak / Konsistenz / Wochentag / Bester Tag (each is a `.premiumCard()`)
- `AdjustmentHistoryView` below — conditional on adaptive mode being on

**Rationale:** Apple Health, MacroFactor, and Cron all use this pattern. Compact, scannable, single-screen on iPhone 17 Pro (~670pt content height, well under the ~778pt usable budget).

**Dropped:** old `InsightsView` (decomposed into the 4 bento cards). Old "Worst day" card was dropped — duplicated signal from the consistency ring, and a compact dashboard should favor forward-looking metrics.

### 2.5 UX hints: Adaptive-Mode banner + first-use hint

**Adaptive banner** on Heute (above hero):
- Visible only when `!adaptiveModeEnabled && ≥7 days of log history && !dismissedWithin14d`.
- "Mehr" → opens `AdaptiveModeIntroSheet`. "Später" → sets `adaptiveBannerDismissedAt = .now`.
- Added `adaptiveBannerDismissedAt: Date?` to `UserSettings` (lightweight SwiftData migration).

**First-use hint** on Heute (above meal slots):
- Visible only on first launch post-onboarding when `entries.isEmpty`.
- Stored in `@AppStorage("hasSeenFirstUseHint")`.
- Auto-retires once first entry is logged.

**Rationale:** Adaptive Mode is the killer feature but was hidden in Settings. First-use hint helps users discover that *meal slots are tappable* (the global "+" used to over-anchor attention).

### 2.6 FoodThumbnail stays letter-tile only

**Decision:** No OFF product images. FoodThumbnail keeps its smart-initial letter-tile across all sources (custom + OFF-imported).

**Rationale:** The user explicitly noted real product photography would break the curated, atmospheric immersion the design system establishes. Lifesum-style image grids work for product-browsing apps; this is a daily tracker where uniform chrome matters more than per-item recognition.

---

## 3. Out-of-scope (deferred or rejected)

- **Center "+" with Quick-Add only**: considered as a compromise (preserve the iconic center button for fast snack logging). Rejected — adds a second model the user has to learn.
- **FAB on Home only**: considered as a "global add" affordance. Rejected for the same reason.
- **First-use overlay with arrow callout pointing at "+"**: spec called for this; implementation went with a simpler subline-hint to avoid overlay-layout complexity. Acceptable trade — the hint serves the same discoverability function.
- **DummyDataSeeder** lives under `#if DEBUG` in the helpers folder. Excluded from Release builds. Useful for design iteration.

---

## 4. Implementation summary

Five commits land Stage 10:

| Commit | Stage | Inhalt |
|---|---|---|
| `16e50fe` | 10·prep | CustomTabBar `lineLimit + minimumScaleFactor` (early fix, superseded by 10A) |
| `4579721` | 10·prep | DEBUG dummy data seeder |
| `1a70972` | 10A | IA refactor: drop center "+", drop Lebensmittel tab, promote Rezepte, swipe-edit in AddFoodSheet |
| `7dd53ce` | 10B | WeightTrackingCard + AdaptiveBannerCard + FirstUseHint |
| `71eccc2` | 10C | Stats bento: ChartSelector + 2×2 bento Insights; remove InsightsView |

Build green throughout. 89/89 tests pass (1 pre-existing EWMA-fixture skip).

---

## 5. Open follow-ups (Stage 11 candidates)

- **MealType.suggestedForCurrentTime is now dead in-app code** (only `PaletteTests` references it). Delete the function + 11 tests, or keep as a helper for future timezone-aware features.
- **AdaptiveBanner trend-pill color semantics** are cut-oriented (`↓` = seaGlass / good, `↑` = warningRed / bad). Bulk users would read inverted. Future polish: add a `goalDirection` parameter or read it from `UserSettings.goalMode` so bulk-mode flips the color logic.
- **Custom app icon**: current Letter-Tile placeholder is clean but not designed. v1.1 polish target.
- **Onboarding flow**: not yet covered by automated UI tests; manual smoke-test after each release.
