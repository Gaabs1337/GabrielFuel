# Phase 2 — Adaptive Algorithm Design

**Date:** 2026-05-04
**Project:** GabrielFuel (iOS Calorie Tracker)
**Phase:** 2 — MacroFactor-style adaptive expenditure tracking
**Estimated effort:** 30–40 hours
**Math feasibility:** Medium-high (published methods, no ML)
**UX risk:** High if edge cases handled poorly

---

## 1. Goal

Replace the static `dailyCalorieGoal` with a self-adapting target that uses the user's actual logged data and weight trend to weekly recommend a calorie target adjustment. Differentiates GabrielFuel from MyFitnessPal-class trackers and pulls it into the MacroFactor tier — without a backend, ML, or paid subscriptions.

## 2. Scope

**In Phase 2:**
- Onboarding flow for adaptive mode (activation in Settings)
- Tiered TDEE estimation using HealthKit data when available
- EWMA trend-weight calculation (adaptive α for weighing gaps)
- Weekly check-in flow (Sunday) with confidence-gated recommendations
- Forecast widget on Home (ETA to target weight, based on effective rate)
- Adjustment history (audit trail in Stats)
- Plateau detection with re-feed/recalibration suggestion
- Edit/skip mechanics for user agency

**Explicitly out of Phase 2 (deferred to Phase 3):**
- Daily calorie targets that vary with Apple Watch activity (training day = more kcal)
- Automatic re-feed weeks (only suggested, not auto-applied)
- Push notifications for check-in reminders
- Confidence bands on forecast (single ETA only)
- MAD-based outlier detection (STDEV used in v1; MAD is a one-line swap if false-positives appear)

## 3. User Modes

### 3.1 Decision: Mode B+ (Collaborative with Confidence Gate)

The algorithm proposes changes; the user accepts, edits, or skips. Three reinforcing safeguards:

1. **Confidence Gate** — Algorithm refuses to suggest if data quality is insufficient. "This week, no adjustment — data not sufficient" is a *feature*, not a bug. Better than recommending against noise.
2. **Forecast diff** — Suggestion is shown with a forecast preview ("Current trend: −0.2 kg/wk → with new target: −0.45 kg/wk"). User decides informed, not blind.
3. **Editable + Skip** — User can tweak the suggested number directly. "Skip this week" excludes the week from EWMA updates (illness, travel, period). Next week recomputes with extended data.

**Rejected alternatives:**
- *Coach Mode (auto-apply)* — undermines the trust-building required for v1. May graduate to this in v2 once track record exists.
- *Tiered auto-apply (small changes silent, big ones asked)* — visibility loss erodes the very trust Mode B+ builds.

## 4. Goal Definition

### 4.1 Decision: A+ (Rate primary, target weight optional)

```
User configures:
├── Mode:           Cut / Maintain / Bulk
├── Rate:           kg/week (e.g. -0.5)         ← algorithm input
└── Target weight:  kg (optional)               ← display only
```

Forecast ETA is computed from the **effective rate** (last 14 d EWMA slope), not the user's target rate. This makes the forecast honest:
- User slower than planned → ETA drifts later (visible feedback)
- User faster → ETA arrives earlier
- User against direction (gaining during cut) → "Trend is opposed — recommendation deferred"

The target weight never feeds the algorithm. Missing the deadline cannot make recommendations more aggressive — that was the failure mode of "target weight + deadline" goal models.

## 5. Onboarding Flow

The MVP "no onboarding screens" principle applied to the app at large; Phase 2 introduces a feature that genuinely needs setup. Onboarding triggers **only on activation** of adaptive mode in Settings; users who don't activate keep the original zero-onboarding flow.

### 5.1 Tier-Selected Onboarding

Determined automatically from existing data:

**Tier 1 — Power user (≥14 d logging + ≥5 weighings already in DB):**
Single sheet, 3 fields:
- Mode: Cut / Maintain / Bulk
- Rate: slider (e.g. −1.0 to +0.5 kg/week)
- Target weight (optional)

App computes initial TDEE from the user's own data. No demographics requested.

**Tier 2 — New user / insufficient data:**
Two sheets:
- *Sheet 1 — Demographics:* Sex, year of birth, height (cm)
- *HealthKit permission prompt* (with explanation of why it improves estimation)
- *Sheet 2 — Goal:* Mode + Rate + optional target weight

App computes initial TDEE using the highest-tier source available (see §6).

### 5.2 Explicitly Excluded from Onboarding

- **Activity level picker.** HealthKit data replaces self-report. If HealthKit is denied, fallback uses BMR × 1.5 — a generic but median-correct multiplier. Real data converges in ~14 days regardless of starting point.
- **Confidence/aggressiveness sliders.** Internal algorithm parameters; not exposed to users in v1.

## 6. Initial TDEE Hierarchy

Used for the first 14 days before enough user data exists. After 14 days, Tier 1 logic (data-driven) always wins.

```
Tier 1 — User data (≥14 d logged + ≥5 weighings)
   tdee = mean(calories_logged_14d) − (trend_change_14d × 7700) / 14

Tier 2 — Apple Watch energy data (≥14 d basalEnergy + activeEnergy)
   tdee = mean(basal_14d + active_14d)

Tier 3 — Step-based estimation (HealthKit stepCount available)
   tdee = BMR_mifflin × step_multiplier(median_steps_14d)
   where step_multiplier:
     <  5,000  → 1.30
     5,000–7,500   → 1.40
     7,500–10,000  → 1.50
     10,000–12,500 → 1.65
     >  12,500 → 1.80

Tier 4 — Fallback (no HealthKit, no data)
   tdee = BMR_mifflin × 1.50

BMR (Mifflin-St. Jeor):
   male:    10 × kg + 6.25 × cm − 5 × age + 5
   female:  10 × kg + 6.25 × cm − 5 × age − 161
```

The active tier is stored in `UserSettings.tdeeSource` and surfaced to the user (Settings → adaptive sheet → "TDEE source: Apple Watch ⓘ"). Transparency without overwhelm.

## 7. Mathematics

### 7.1 EWMA Trend Weight (Adaptive α)

Trend weight smooths daily fluctuations from water, glycogen, GI contents.

```
On each new weighing:
  days_gap = today − last_weighing_date
  α_eff   = 1 − 0.9^days_gap
  trend_new = α_eff × weight_today + (1 − α_eff) × trend_old
```

| Days since last | α_effective |
|-----------------|-------------|
| 1 (daily)       | 0.10        |
| 3               | 0.27        |
| 7 (weekly)      | 0.52        |
| 14              | 0.77        |

The base `0.1` corresponds to a half-life of about 6.6 days for daily weighings — standard for Hacker's Diet / TrendWeight / MacroFactor. The adaptive form correctly weights infrequent weighings without lag.

**Initialization:** Trend is undefined until the user has accumulated **≥5 weighings total** (lifetime, any cadence). Initial trend = mean of those weighings, anchored at the date of the most recent. Until then, the algorithm cannot run.

*Note on the `≥5 lifetime` (initialization) vs. `≥4 in last 7 days` (confidence gate, §7.2):* the former is a one-time bootstrapping requirement; the latter is a rolling per-week check. They are independent thresholds, not duplicates.

**Days without weighing:** Trend is *not* updated. New information enters only with new measurements.

### 7.2 Confidence Gate

Recommendation is computed only if **all three** are true for the trailing 7 days:

```
weighings_count_7d  ≥ 4
log_days_count_7d   ≥ 5
trend_stddev_7d     < 1.5 kg
```

Failures map to honest UI states:
- "Log your weight more often this week — currently {n} of needed 4 weighings"
- "Log meals more days — currently {n} of needed 5 days"
- "High variance detected (possible water/period spike) — waiting for trend to stabilize"

### 7.3 Weekly Adjustment

```
1. TDEE estimate (rolling 14d):
     tdee = mean(calories_logged_14d) − (trend_change_14d × 7700) / 14

2. Raw target:
     raw_target = tdee + (goal_rate × 7700) / 7
     where goal_rate is in kg/week (negative for cut)

3. Bounded adjustment:
     adjustment = clamp(raw_target − current_target, −150, +150)
     new_target = current_target + adjustment

4. Quantize to 25-kcal steps:
     final_target = round(new_target / 25) × 25
```

**Why constant 7700 kcal/kg in both backout and forward:** Mathematical consistency. Real-world fat-loss energy density varies (water, glycogen, lean mass), but those second-order effects get absorbed by the weekly re-calibration loop. A mixed constant (e.g. 7700 for backout, 7000 forward) introduces systematic drift that fights the loop instead of cooperating with it.

**Why ±150 kcal cap (absolute, not %):** Real-world stability matters more than mathematical optimality. A 20% relative cap on a 2,200 kcal target is 440 kcal — a dramatic week-over-week change that disrupts both the user's habits and their food-logging precision. ±150 kcal is large enough to converge in 2–3 weeks for any realistic situation, small enough to never disrupt.

**Multi-week convergence:** When the math wants more than ±150, the UI shows: "This week: +75 kcal · Full adjustment over ~2 weeks." Transparent rather than mysterious.

**User-edited targets are also quantized.** When the user taps "Edit" and enters a custom value, that value is rounded to the nearest 25-kcal step before storage. Keeps `current_target` always quantized, so subsequent adjustments don't accumulate fractional drift.

### 7.4 Plateau Detection

Each week's recommendation is annotated with plateau status:

```
if trend_history < 28 days:
   isPlateau = false                 // not enough history to judge
else:
   trend_change_28d = trend_today − trend_28d_ago
   isPlateau = abs(trend_change_28d) < 0.1 kg AND mode ≠ Maintain
```

When detected, suggestion includes:
> "Plateau for 4 weeks. Options: Re-feed week (1 week at maintenance) or recalibrate TDEE."

No automated re-feed in v1 — surfacing the option only.

### 7.5 Forecast (Display, not Algorithm)

Computed live for Home/Stats display, independent of weekly check-in:

```
if trend_history < 14 days:
   forecast = "Forecast available after 14 days of trend data"
else:
   effective_rate = (trend_today − trend_14d_ago) / 2   // kg/week

   if abs(effective_rate) < 0.05:                       // near-zero rate
      forecast = "Trend stable — recommendation pending"
   else if sign(effective_rate) ≠ sign(goal_rate):
      forecast = "Trend opposed — adjustment due at next check-in"
   else if target_weight is nil:
      forecast = "Trend: {effective_rate} kg/week"      // no ETA, just rate
   else:
      weight_delta = abs(trend_today − target_weight)
      eta_weeks    = weight_delta / abs(effective_rate)
      eta_date     = today + eta_weeks × 7
```

Forecast updates with every new weighing — gives daily passive feedback without nagging.

## 8. UI Architecture

Decision: **Distributed (Pattern A)** — fits Phase 2 into the existing 4-tab structure without adding a 5th tab.

### 8.1 Home Tab (`HomeView`)

Two new components, both below the existing kcal ring + macro bar:

**ForecastCard** — passive, always visible (when adaptive enabled + confidence sufficient):
```
┌──────────────────────────────────┐
│ Forecast                         │
│ At current trend: 75 kg          │
│ in ≈ 8.4 weeks (~28. Juni)       │
│ Trend: −0.42 kg/week             │
└──────────────────────────────────┘
```

If `effective_rate` opposes `goal_rate`:
> "Trend opposed — adjustment due at Sunday's check-in"

**WeeklyCheckinCard** — appears Sundays when due, persists until acted on:
```
┌──────────────────────────────────┐
│ Weekly check-in                  │
│ Suggested: 2,150 kcal (−50)      │
│ Reason: trend −0.3 kg/wk,        │
│         goal −0.5 kg/wk          │
│ ───────────────────────────────  │
│ Forecast with new target:        │
│ −0.45 kg/wk → 75 kg in 6.7 wk    │
│ ───────────────────────────────  │
│ [Apply]  [Edit]  [Skip week]     │
└──────────────────────────────────┘
```

If confidence gate failed: shows reason and how many days until enough data.

### 8.2 Stats Tab (`StatsView`)

New section *above* existing charts (when adaptive enabled):

- **Trend weight overlay** — extend existing `WeightChartView` with an additional `LineMark` for trend (`α`-smoothed line), overlaid on existing raw weight points. No new chart view; one new series.
- **Adjustment history** (table, last 12 entries with "Show all" link to a separate full-history view):
  ```
  Wk  Date         Old → New  Change   Status     Reason
  18  04.05.2026   2200 → 2150  −50    Applied    Trend lag
  17  27.04.2026   ─                   Skipped    User: travel
  16  20.04.2026   2200 → 2200    0    Insufficient data
  ```

### 8.3 Settings Tab — Pattern 1: Goal Row Mutates

Existing goal row in Settings transforms based on adaptive mode:

```
Static mode:    Daily calorie goal: 2,200            ›
Adaptive mode:  Calorie goal: 2,150 · Adaptive       ›
```

Tap → detail sheet:
```
┌─────────────────────────────────┐
│ Calorie goal                  ✕ │
├─────────────────────────────────┤
│ ◉ Static          ○ Adaptive    │
├─────────────────────────────────┤
│ Current target          2,150   │
│ Mode                    Cut     │
│ Rate           −0.5 kg/week     │
│ Target weight        75 kg ›    │
│ TDEE source       Apple Watch ⓘ │
│                                 │
│ Last check-in        3 days ago │
│ Adjustment history            › │
│                                 │
│ Re-run setup                  › │
└─────────────────────────────────┘
```

Toggle Static/Adaptive at the top is the single switch — flipping to Adaptive triggers the onboarding flow inline. Flipping back to Static restores the static goal (preserving the last adaptive value as default).

## 9. Data Model Changes

### 9.1 `UserSettings` — Extended

New fields (all optional/defaulted to preserve backward compat):
```swift
@Model
class UserSettings {
    // ... existing fields ...

    var adaptiveModeEnabled: Bool       // default false

    // Demographics (Tier 2 onboarding)
    var sex: Sex?                       // .male / .female
    var birthYear: Int?                 // future-proof vs. age
    var heightCm: Double?

    // Goal definition
    var goalMode: GoalMode?             // .cut / .maintain / .bulk
    var weeklyRateKg: Double?           // negative for cut
    var targetWeightKg: Double?         // optional

    // TDEE state
    var initialTDEE: Double?            // computed at activation
    var tdeeSource: TDEESource?         // for UI transparency
    var tdeeLastRecalibratedAt: Date?
}

enum Sex: String, Codable { case male, female }
enum GoalMode: String, Codable { case cut, maintain, bulk }
enum TDEESource: String, Codable {
    case userData       // Tier 1
    case healthKitEnergy // Tier 2
    case healthKitSteps // Tier 3
    case mifflin        // Tier 4
}
```

### 9.2 New Model: `WeeklyCheckin`

Audit trail for every weekly recommendation, accepted or not:
```swift
@Model
class WeeklyCheckin {
    var id: UUID
    var date: Date                      // Sunday of the week (unique — at most one row per Sunday)
    var status: CheckinStatus
    var oldTarget: Double               // kcal before this checkin
    var suggestedTarget: Double?        // nil if confidence-gated
    var appliedTarget: Double?          // nil if skipped/ignored
    var reasonCode: ReasonCode          // for UI explanation

    // Snapshot of underlying data (for "why?" and TDEE drift detection)
    var trendWeight: Double?
    var trendChange14d: Double?
    var avgCaloriesLogged14d: Double?
    var tdeeEstimate: Double?           // used by next week's drift detection
    var weighingsCount7d: Int
    var logDaysCount7d: Int
    var trendStddev7d: Double?

    var createdAt: Date
}

enum CheckinStatus: String, Codable {
    case applied
    case edited
    case skipped
    case ignored          // user didn't act, week passed
    case insufficientData // confidence gate failed
}

enum ReasonCode: String, Codable {
    case trendOnTrack
    case trendLag
    case trendOverpace
    case trendOpposed
    case plateau
    case insufficientWeighings
    case insufficientLogDays
    case highVariance       // period/water spike
    case userSkipped
    case userEdited
}
```

**Trend weight is NOT persisted** — always recomputed on demand from `WeightEntry` history. Avoids stale-state bugs and keeps the EWMA function pure.

## 10. Edge Cases (Behavior Specification)

| Edge case | Detection | Behavior |
|-----------|-----------|----------|
| Period water spike | `trend_stddev_7d ≥ 1.5 kg` | Confidence gate → "high variance" message; no recommendation |
| Skipped meals/illness/travel | User taps "Skip week" | `WeeklyCheckin.status = .skipped`; **EWMA continues normally** (single-week noise is absorbed by α=0.1 smoothing); next check-in recomputes adjustment 7 days later. Skip means "don't recommend this week", not "delete this week's data". |
| User ignores 3+ weeks | No automated nudge | Card stays on Home; no eskalation. Brief intentionally avoided notifications. |
| Plateau (4+ weeks no movement) | `abs(trend_28d) < 0.1 AND mode ≠ maintain` | Suggestion includes plateau alert with re-feed/recalibrate options |
| User edits suggestion | "Edit" button on card | `WeeklyCheckin.status = .edited`, `appliedTarget = user_value` (logged for history) |
| Trend opposes goal | `sign(effective_rate) ≠ sign(goal_rate)` | Forecast says "opposed"; check-in card explains: "Adjustment available next check-in if trend persists" |
| First 14 days post-onboarding | Confidence gate naturally fails | "Sammeln Daten — empfehlung ab Tag X" message |
| Weighing absent ≥14 days | EWMA doesn't update | Forecast greys out; check-in shows "Need weighings to recommend" |
| User changes goal mid-week | Settings sheet edit | Recomputes target *immediately* using current TDEE estimate; no waiting for Sunday |
| Switching off adaptive mode | Toggle in Settings | Reverts to static `dailyCalorieGoal`, preserved value = last adaptive target |
| TDEE drift (logging accuracy changes) | `abs(tdee_estimate_thisWeek − tdee_estimate_lastWeek) > 300`, where `tdee_estimate_lastWeek` is read from previous `WeeklyCheckin.tdeeEstimate` | Annotate this week's check-in card: "TDEE estimate shifted significantly — possible logging accuracy change. Adjustment is conservative (capped at ±150) to avoid over-correcting." |
| User reaches target weight | Cut + `trend_weight ≤ target_weight`, or Bulk + `trend_weight ≥ target_weight` (Maintain ignored — no target weight typical) | Surface "🎯 Target reached" card on Home; suggest switching to Maintain mode |

## 11. Service Layer Changes

New service:
- `AdaptiveAlgorithmService` — `enum` namespace with `static func` members (no instances, no state, no SwiftData direct access). Takes input snapshots and `WeightEntry`/`LogEntry` arrays, returns recommendation structs. Easy to unit-test, deterministic, no side effects.

Extended:
- `HealthKitService` — add reads for `basalEnergyBurned` (already had `activeEnergyBurned`) and aggregation helpers.

New helper:
- `TrendWeightCalculator` — pure function: `(weighings: [WeightEntry]) -> [(date: Date, trend: Double)]`. No state.

## 12. Testing Strategy

Unit tests against `AdaptiveAlgorithmService`:
- TDEE estimation correctness across all 4 tiers
- EWMA initialization with <5, exactly 5, >5 weighings
- Adaptive α at gap = 1, 3, 7, 14, 30 days
- Confidence gate trigger conditions (each condition independently + combined)
- Weekly adjustment math: on-track (zero adjustment), under-pace, over-pace, opposed
- Cap clamping and 25-kcal quantization
- Plateau detection at exact threshold
- Forecast ETA calculation (zero rate edge case, opposed direction)

UI/integration smoke tests:
- Onboarding Tier 1 vs Tier 2 path selection by data presence
- Goal-row mutation in Settings on adaptive toggle
- Check-in card appears Sunday, persists, disappears after action
- Stats history list ordering and reasonCode → German string mapping

## 13. Out-of-Scope Reminders (Phase 3+)

Logged here so they don't accidentally creep into Phase 2 implementation:
- Variable daily targets (training day vs. rest day)
- Auto-applied re-feeds
- Push notifications for check-in reminders
- Confidence bands (±range) on forecast ETA
- MAD-based outlier detection (one-line replacement of STDEV if false-positive rate becomes a problem)
- Diet-break coaching ("you've been cutting 12 weeks, take 1 week at maintenance")
- A/B confidence threshold tuning by user behavior
- Body recomposition mode (rate=0 + lean-mass tracking)

## 14. Open Questions for Implementation Plan

These do not block design approval but should be revisited when writing the implementation plan:

- Migration strategy: existing users have a static `dailyCalorieGoal`. On first app launch after Phase 2 ships, do they see *anything* prompting them to consider adaptive mode, or is it pure pull?
- Localization: all new German strings need consolidation; current codebase has them scattered.
- Where does the `WeeklyCheckin` Sunday job actually fire — on app open after Sunday 00:00? On a BGTask? (BGTask requires capability addition.)
- HealthKit re-permission for `basalEnergyBurned` — existing permission was `activeEnergyBurned` only.

## 15. Definition of Done

Phase 2 ships when:
- [ ] User can activate adaptive mode in Settings; tier-correct onboarding fires
- [ ] Trend weight visible on Stats and forecast visible on Home
- [ ] Sunday check-in card appears, allows apply/edit/skip
- [ ] All 12 edge cases in §10 behave per spec (verified manually + unit tests)
- [ ] Adjustment history shows last 12 weeks correctly
- [ ] Confidence gate failures show explanatory text, not silent
- [ ] Toggle from adaptive → static works without data loss
- [ ] All new math functions have unit-test coverage
- [ ] No regressions in existing Phase 1 functionality
