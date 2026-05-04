# Phase 2 — Adaptive Algorithm Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add MacroFactor-style adaptive calorie target that uses EWMA trend-weight + rolling 14-day TDEE estimation to weekly recommend kcal adjustments, with a confidence gate, forecast preview, and edit/skip mechanics.

**Architecture:** Pure-functional algorithm layer (`AdaptiveAlgorithmService` enum with static funcs) consumes `WeightEntry`/`LogEntry` arrays and returns recommendation structs. New `WeeklyCheckin` SwiftData model records each weekly recommendation outcome. UI is distributed across existing tabs: Home gets `ForecastCard` + `WeeklyCheckinCard`, Stats gets trend overlay + adjustment history, Settings goal row mutates between static/adaptive states with detail sheet.

**Tech Stack:** Swift 5.9+, SwiftUI, SwiftData, Swift Charts, HealthKit, XCTest. iOS 17+. No new dependencies.

**Spec reference:** `docs/superpowers/specs/2026-05-04-adaptive-algorithm-design.md`

---

## File Structure

**New files (in `GabrielFuel/GabrielFuel/`):**
```
Models/
  AdaptiveTypes.swift           — enums (Sex, GoalMode, TDEESource, CheckinStatus, ReasonCode) + AdjustmentSuggestion struct
  WeeklyCheckin.swift           — SwiftData @Model
Helpers/
  MifflinStJeor.swift           — pure BMR calculation
  TrendWeightCalculator.swift   — pure EWMA function
  StepMultiplier.swift          — pure step-count → activity multiplier
Services/
  AdaptiveAlgorithmService.swift — main algorithm (enum namespace, static funcs)
Views/Settings/
  CalorieGoalDetailSheet.swift   — Pattern 1 detail sheet
  AdaptiveOnboardingTier1View.swift — single-sheet onboarding (power user)
  AdaptiveOnboardingTier2View.swift — multi-sheet onboarding (new user)
Views/Home/
  ForecastCard.swift             — passive forecast display
  WeeklyCheckinCard.swift        — active check-in card with apply/edit/skip
  EditTargetSheet.swift          — manual target editing with 25-kcal quantization
  TargetReachedCard.swift        — celebratory card when goal hit
Views/Stats/
  AdjustmentHistoryView.swift    — last 12 entries summary
  AllAdjustmentsView.swift       — full history (Show All target)
```

**New test files (in `GabrielFuelTests/`):**
```
MifflinStJeorTests.swift
TrendWeightCalculatorTests.swift
StepMultiplierTests.swift
AdaptiveAlgorithmServiceTests.swift
WeeklyCheckinComputationTests.swift
```

**Modified files:**
```
Models/UserSettings.swift                — add adaptive fields
Services/HealthKitService.swift          — add basalEnergyBurned read + aggregation helpers
Views/Settings/SettingsView.swift        — replace static kcal row with mutating row
Views/Home/HomeView.swift                — integrate ForecastCard + WeeklyCheckinCard
Views/Stats/StatsView.swift              — add adjustment history section
Views/Stats/WeightChartView.swift        — add trend-weight overlay
```

---

## Wave 0 — Foundation Setup

### Task 0.1: Initialize git repository

**Files:**
- Modify: `.gitignore` (create)

- [ ] **Step 1: Create .gitignore at project root**

Path: `/Users/gabs/Documents/Claude_Code/Calory_tracker/.gitignore`

```
.DS_Store
xcuserdata/
*.xcuserstate
*.xcuserdatad/
build/
DerivedData/
*.swp
.swiftpm/
```

- [ ] **Step 2: Initialize repo and make initial commit**

Run from `/Users/gabs/Documents/Claude_Code/Calory_tracker/`:
```bash
git init
git add .
git commit -m "chore: initial commit of Phase 1 MVP + Phase 2 design spec"
```

Expected: repository created with all current files committed.

### Task 0.2: Add unit-test target in Xcode

**Files:** none (manual Xcode step)

- [ ] **Step 1: Add test target in Xcode**

Open `GabrielFuel.xcodeproj` in Xcode → File → New → Target → iOS Unit Testing Bundle → Product Name: `GabrielFuelTests` → Finish. Set the target's "Host Application" to `GabrielFuel`.

- [ ] **Step 2: Verify the test target builds**

Run from `/Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel/`:
```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests 2>&1 | tail -20
```

Expected: build succeeds, the auto-generated `GabrielFuelTests.swift` test passes.

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel.xcodeproj GabrielFuelTests
git commit -m "chore: add unit-test target GabrielFuelTests"
```

### Task 0.3: Create empty source folders

**Files:** none yet (placeholder commit)

- [ ] **Step 1: Verify existing folder structure**

```bash
ls /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel/GabrielFuel/Helpers
ls /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel/GabrielFuel/Services
ls /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel/GabrielFuel/Models
```

Expected: `Helpers/`, `Services/`, `Models/` exist. No new folder needed for this task.

---

## Wave 1 — Pure Math (TDD)

### Task 1.1: Define adaptive types

**Files:**
- Create: `GabrielFuel/GabrielFuel/Models/AdaptiveTypes.swift`

- [ ] **Step 1: Write the file**

```swift
import Foundation

/// Biological sex used by Mifflin-St. Jeor BMR formula. Only used as a Tier-4 fallback
/// when no HealthKit data is available — real-world data overrides demographics within ~14 days.
enum Sex: String, Codable {
    case male
    case female
}

/// User's intended weight trajectory.
enum GoalMode: String, Codable, CaseIterable {
    case cut       // Negative weeklyRateKg
    case maintain  // weeklyRateKg = 0
    case bulk      // Positive weeklyRateKg

    var displayName: String {
        switch self {
        case .cut: return "Cut"
        case .maintain: return "Maintain"
        case .bulk: return "Bulk"
        }
    }
}

/// Tier of data used for the initial TDEE estimate. Surfaced in UI for transparency.
enum TDEESource: String, Codable {
    case userData       // Tier 1: ≥14d logging + ≥5 weighings
    case healthKitEnergy // Tier 2: Apple Watch basalEnergy + activeEnergy
    case healthKitSteps // Tier 3: HealthKit stepCount + Mifflin BMR
    case mifflin        // Tier 4: Pure Mifflin × 1.5 fallback

    var displayName: String {
        switch self {
        case .userData: return "Eigene Daten"
        case .healthKitEnergy: return "Apple Watch"
        case .healthKitSteps: return "Schrittdaten"
        case .mifflin: return "Schätzung"
        }
    }
}

/// Lifecycle status of one weekly check-in.
enum CheckinStatus: String, Codable {
    case applied          // User accepted the suggestion as-is
    case edited           // User modified the suggested target
    case skipped          // User explicitly skipped this week
    case ignored          // Week passed with no user action
    case insufficientData // Confidence gate refused to suggest
}

/// Why the algorithm produced the result it did. Drives UI explanation strings.
enum ReasonCode: String, Codable {
    case trendOnTrack         // No adjustment needed
    case trendLag             // Losing slower than goal → reduce kcal
    case trendOverpace        // Losing faster than goal → increase kcal
    case trendOpposed         // Trend in opposite direction
    case plateau              // 4+ weeks no movement
    case insufficientWeighings
    case insufficientLogDays
    case highVariance         // STDEV gate (period/water spike)
    case userSkipped
    case userEdited
}

/// Result of running the algorithm for one week. The view layer renders this directly.
struct AdjustmentSuggestion: Equatable {
    /// Suggested target after clamping & quantization. nil iff confidenceGateFailed.
    let suggestedTarget: Double?
    let oldTarget: Double
    /// suggestedTarget − oldTarget, nil when no suggestion.
    let kcalDiff: Double?
    let reasonCode: ReasonCode
    /// True when math wanted >150 kcal change but got clamped — UI shows "over ~N weeks" hint.
    let multiWeekConvergence: Bool
    /// Snapshot of the inputs, persisted into WeeklyCheckin for audit trail + drift detection.
    let dataSnapshot: DataSnapshot
}

/// Underlying numeric state at the moment a suggestion was computed.
struct DataSnapshot: Equatable {
    let trendWeight: Double?
    let trendChange14d: Double?
    let avgCaloriesLogged14d: Double?
    let tdeeEstimate: Double?
    let weighingsCount7d: Int
    let logDaysCount7d: Int
    let trendStddev7d: Double?
}
```

- [ ] **Step 2: Verify the file compiles by building the main target**

```bash
cd /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Models/AdaptiveTypes.swift
git commit -m "feat: add adaptive algorithm types (enums + suggestion struct)"
```

### Task 1.2: Mifflin-St. Jeor BMR — TDD

**Files:**
- Create: `GabrielFuel/GabrielFuel/Helpers/MifflinStJeor.swift`
- Create: `GabrielFuelTests/MifflinStJeorTests.swift`

- [ ] **Step 1: Write failing tests**

`GabrielFuelTests/MifflinStJeorTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class MifflinStJeorTests: XCTestCase {
    func test_male_30y_180cm_80kg() {
        // 10*80 + 6.25*180 − 5*30 + 5 = 800 + 1125 − 150 + 5 = 1780
        let bmr = MifflinStJeor.bmr(sex: .male, weightKg: 80, heightCm: 180, ageYears: 30)
        XCTAssertEqual(bmr, 1780, accuracy: 0.01)
    }

    func test_female_30y_165cm_60kg() {
        // 10*60 + 6.25*165 − 5*30 − 161 = 600 + 1031.25 − 150 − 161 = 1320.25
        let bmr = MifflinStJeor.bmr(sex: .female, weightKg: 60, heightCm: 165, ageYears: 30)
        XCTAssertEqual(bmr, 1320.25, accuracy: 0.01)
    }

    func test_age_from_birthYear_currentYear2026() {
        let age = MifflinStJeor.ageInYears(birthYear: 1990, today: Self.dateFor(year: 2026, month: 5, day: 1))
        XCTAssertEqual(age, 36)
    }

    func test_age_uses_january_first_assumption() {
        // We don't store birth date, only birth year — so age increments on Jan 1 of any year
        let age = MifflinStJeor.ageInYears(birthYear: 1990, today: Self.dateFor(year: 2026, month: 1, day: 1))
        XCTAssertEqual(age, 36)
    }

    private static func dateFor(year: Int, month: Int, day: Int) -> Date {
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day
        return Calendar(identifier: .gregorian).date(from: c)!
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/MifflinStJeorTests 2>&1 | tail -10
```

Expected: compilation error: "Cannot find 'MifflinStJeor'".

- [ ] **Step 3: Implement MifflinStJeor**

`GabrielFuel/GabrielFuel/Helpers/MifflinStJeor.swift`:
```swift
import Foundation

/// Mifflin-St. Jeor BMR estimation. Used as the floor for Tier 3/4 TDEE calculations.
/// Note: We store `birthYear` (Int) rather than full birth date — age advances on January 1.
enum MifflinStJeor {
    /// Returns Basal Metabolic Rate in kcal/day.
    static func bmr(sex: Sex, weightKg: Double, heightCm: Double, ageYears: Int) -> Double {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(ageYears)
        switch sex {
        case .male: return base + 5
        case .female: return base - 161
        }
    }

    /// Year-only age calculation. `today` injectable for testing.
    static func ageInYears(birthYear: Int, today: Date = Date()) -> Int {
        let cal = Calendar(identifier: .gregorian)
        let currentYear = cal.component(.year, from: today)
        return currentYear - birthYear
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/MifflinStJeorTests 2>&1 | tail -10
```

Expected: 4 tests pass.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Helpers/MifflinStJeor.swift GabrielFuelTests/MifflinStJeorTests.swift
git commit -m "feat: add Mifflin-St. Jeor BMR helper with tests"
```

### Task 1.3: Step-multiplier — TDD

**Files:**
- Create: `GabrielFuel/GabrielFuel/Helpers/StepMultiplier.swift`
- Create: `GabrielFuelTests/StepMultiplierTests.swift`

- [ ] **Step 1: Write failing tests**

`GabrielFuelTests/StepMultiplierTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class StepMultiplierTests: XCTestCase {
    func test_under_5000_returns_1_30() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 0), 1.30, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 4999), 1.30, accuracy: 0.001)
    }

    func test_5000_to_7500_returns_1_40() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 5000), 1.40, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 7499), 1.40, accuracy: 0.001)
    }

    func test_7500_to_10000_returns_1_50() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 7500), 1.50, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 9999), 1.50, accuracy: 0.001)
    }

    func test_10000_to_12500_returns_1_65() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 10000), 1.65, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 12499), 1.65, accuracy: 0.001)
    }

    func test_12500_and_above_returns_1_80() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 12500), 1.80, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 30000), 1.80, accuracy: 0.001)
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/StepMultiplierTests 2>&1 | tail -5
```

Expected: "Cannot find 'StepMultiplier'".

- [ ] **Step 3: Implement**

`GabrielFuel/GabrielFuel/Helpers/StepMultiplier.swift`:
```swift
import Foundation

/// Maps a daily step count to an activity multiplier applied to BMR for Tier 3 TDEE estimation.
/// Boundaries are inclusive on the lower bound (e.g. exactly 5000 → 1.40 not 1.30).
enum StepMultiplier {
    static func multiplier(for steps: Int) -> Double {
        switch steps {
        case ..<5000: return 1.30
        case 5000..<7500: return 1.40
        case 7500..<10000: return 1.50
        case 10000..<12500: return 1.65
        default: return 1.80
        }
    }
}
```

- [ ] **Step 4: Run to verify pass**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/StepMultiplierTests 2>&1 | tail -5
```

Expected: 5 tests pass.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Helpers/StepMultiplier.swift GabrielFuelTests/StepMultiplierTests.swift
git commit -m "feat: add step-count → activity multiplier helper"
```

### Task 1.4: TrendWeightCalculator (EWMA) — TDD

**Files:**
- Create: `GabrielFuel/GabrielFuel/Helpers/TrendWeightCalculator.swift`
- Create: `GabrielFuelTests/TrendWeightCalculatorTests.swift`

- [ ] **Step 1: Write failing tests**

`GabrielFuelTests/TrendWeightCalculatorTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class TrendWeightCalculatorTests: XCTestCase {
    func test_returns_empty_with_fewer_than_5_weighings() {
        let weighings = (1...4).map {
            WeightEntry(weight: 80, date: Self.dateFor(daysAgo: 5 - $0))
        }
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertTrue(trend.isEmpty)
    }

    func test_initial_trend_equals_mean_of_first_5_weighings() {
        // 5 weighings: 80, 80.5, 79.5, 80.2, 80.3 → mean = 80.1
        let values = [80.0, 80.5, 79.5, 80.2, 80.3]
        let weighings = values.enumerated().map { (idx, v) in
            WeightEntry(weight: v, date: Self.dateFor(daysAgo: 5 - idx))
        }
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.count, 1, "Bootstrap produces one anchored trend point")
        XCTAssertEqual(trend.first!.trend, 80.1, accuracy: 0.01)
    }

    func test_alpha_for_daily_weighing_is_0_10() {
        // 6 weighings, all consecutive days — sixth weighing applies α=0.1
        // Initial trend after 5 = 80.0
        // 6th weighing = 81.0 (1 day gap), α = 1 − 0.9^1 = 0.1
        // new_trend = 0.1 * 81 + 0.9 * 80 = 8.1 + 72 = 80.1
        let weighings = (0...5).map { i in
            WeightEntry(weight: i == 5 ? 81.0 : 80.0, date: Self.dateFor(daysAgo: 5 - i))
        }
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.count, 2)
        XCTAssertEqual(trend.last!.trend, 80.1, accuracy: 0.001)
    }

    func test_alpha_for_3_day_gap_is_0_27() {
        // First 5 weighings produce trend = 80.0 (anchored at day 0)
        // 6th weighing at day +3, weight 82.0
        // α = 1 − 0.9^3 = 1 − 0.729 = 0.271
        // new_trend = 0.271 * 82 + 0.729 * 80 = 22.222 + 58.32 = 80.542
        var weighings = (0..<5).map { i in
            WeightEntry(weight: 80.0, date: Self.dateFor(daysAgo: 10 - i))
        }
        weighings.append(WeightEntry(weight: 82.0, date: Self.dateFor(daysAgo: 3)))
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.last!.trend, 80.542, accuracy: 0.01)
    }

    func test_alpha_for_7_day_gap_is_0_52() {
        // After 5 weighings at trend=80, then 7-day gap with weight 84
        // α = 1 − 0.9^7 = 1 − 0.4783 = 0.5217
        // new_trend = 0.5217 * 84 + 0.4783 * 80 = 43.82 + 38.27 = 82.09
        var weighings = (0..<5).map { _ in
            WeightEntry(weight: 80.0, date: Self.dateFor(daysAgo: 14))
        }
        // Spread anchoring date: last entry of bootstrap is most recent
        weighings = weighings.enumerated().map { (idx, _) in
            WeightEntry(weight: 80.0, date: Self.dateFor(daysAgo: 14 - idx))
        }
        weighings.append(WeightEntry(weight: 84.0, date: Self.dateFor(daysAgo: 3)))
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.last!.trend, 82.09, accuracy: 0.05)
    }

    func test_unsorted_weighings_are_sorted_by_date() {
        // Same data as test_alpha_for_daily_weighing but in reverse order
        var weighings = (0...5).map { i in
            WeightEntry(weight: i == 5 ? 81.0 : 80.0, date: Self.dateFor(daysAgo: 5 - i))
        }
        weighings.reverse()
        let trend = TrendWeightCalculator.computeTrend(weighings: weighings)
        XCTAssertEqual(trend.last!.trend, 80.1, accuracy: 0.001)
    }

    private static func dateFor(daysAgo: Int) -> Date {
        Calendar.current.startOfDay(for: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)))
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/TrendWeightCalculatorTests 2>&1 | tail -5
```

Expected: "Cannot find 'TrendWeightCalculator'".

- [ ] **Step 3: Implement**

`GabrielFuel/GabrielFuel/Helpers/TrendWeightCalculator.swift`:
```swift
import Foundation

/// Pure EWMA-based trend weight calculator. Returns an array of (date, trend) points
/// in chronological order. Empty if fewer than 5 lifetime weighings.
///
/// Formula:
///   bootstrap_trend = mean(first_5_weighings)
///   For each subsequent weighing:
///     days_gap = current.date - previous.date (in days)
///     α_eff = 1 − 0.9^days_gap
///     new_trend = α_eff × current.weight + (1 − α_eff) × prev_trend
///
/// Days without a weighing produce no new trend point — trend updates only on
/// new measurements (Hacker's Diet convention).
enum TrendWeightCalculator {
    private static let baseAlpha = 0.1

    struct TrendPoint: Equatable {
        let date: Date
        let trend: Double
    }

    static func computeTrend(weighings: [WeightEntry]) -> [TrendPoint] {
        guard weighings.count >= 5 else { return [] }
        let sorted = weighings.sorted { $0.date < $1.date }

        // Bootstrap: mean of first 5, anchored at the date of the 5th entry.
        let bootstrap = sorted.prefix(5)
        let initialTrend = bootstrap.reduce(0.0) { $0 + $1.weight } / Double(bootstrap.count)
        let initialDate = bootstrap.last!.date

        var points: [TrendPoint] = [TrendPoint(date: initialDate, trend: initialTrend)]

        // Apply EWMA to each subsequent weighing.
        for weighing in sorted.dropFirst(5) {
            let prev = points.last!
            let daysGap = max(1, daysBetween(prev.date, weighing.date))
            let alpha = 1.0 - pow(1.0 - baseAlpha, Double(daysGap))
            let newTrend = alpha * weighing.weight + (1.0 - alpha) * prev.trend
            points.append(TrendPoint(date: weighing.date, trend: newTrend))
        }
        return points
    }

    private static func daysBetween(_ a: Date, _ b: Date) -> Int {
        let cal = Calendar.current
        let comps = cal.dateComponents([.day], from: a, to: b)
        return comps.day ?? 0
    }
}
```

- [ ] **Step 4: Run to verify pass**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/TrendWeightCalculatorTests 2>&1 | tail -10
```

Expected: 6 tests pass.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Helpers/TrendWeightCalculator.swift GabrielFuelTests/TrendWeightCalculatorTests.swift
git commit -m "feat: add EWMA trend-weight calculator with adaptive alpha"
```

### Task 1.5: AdaptiveAlgorithmService skeleton + TDEE estimation

**Files:**
- Create: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Create: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Write failing TDEE tests**

`GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class AdaptiveAlgorithmServiceTests: XCTestCase {
    // MARK: TDEE estimation (Tier 1)

    func test_tdee_tier1_simple_no_weight_change() {
        // User logs 2200 kcal/day for 14 days, no weight change → TDEE = 2200
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let trend14dAgo = 80.0
        let trendToday = 80.0
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: trendToday - trend14dAgo
        )
        XCTAssertEqual(tdee, 2200, accuracy: 1)
    }

    func test_tdee_tier1_500g_loss_in_14d_at_2200kcal() {
        // 14d × 2200 logged, lost 0.5 kg → TDEE = 2200 + (0.5 * 7700)/14 = 2475
        let logs = (0..<14).map { i in
            LogEntry(foodName: "x", calories: 2200, mealType: .breakfast,
                     date: TestDates.dateFor(daysAgo: 14 - i))
        }
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs, trendChange14d: -0.5
        )
        XCTAssertEqual(tdee, 2475, accuracy: 1)
    }

    func test_tdee_tier1_returns_nil_with_too_few_logs() {
        let logs: [LogEntry] = []
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(logs14d: logs, trendChange14d: 0)
        XCTAssertNil(tdee)
    }
}

enum TestDates {
    static func dateFor(daysAgo: Int) -> Date {
        Calendar.current.startOfDay(for: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)))
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/AdaptiveAlgorithmServiceTests/test_tdee_tier1_simple_no_weight_change 2>&1 | tail -5
```

Expected: "Cannot find 'AdaptiveAlgorithmService'".

- [ ] **Step 3: Implement minimal AdaptiveAlgorithmService**

`GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`:
```swift
import Foundation

/// Pure-functional namespace. No instances, no state, no SwiftData access. All inputs
/// arrive as primitives or value snapshots; all outputs are value types. This keeps
/// the algorithm fully unit-testable and deterministic.
enum AdaptiveAlgorithmService {

    /// Energy density assumption for both TDEE backout and target-forward (consistent: §7.3 of spec).
    static let kcalPerKg: Double = 7700

    // MARK: - TDEE Estimation

    /// Tier 1 (best): rolling 14d TDEE from user's own data.
    /// Returns nil if logs are empty (signals: fall back to lower tier).
    static func tdeeFromUserData(logs14d: [LogEntry], trendChange14d: Double) -> Double? {
        guard !logs14d.isEmpty else { return nil }
        let avgCal = logs14d.reduce(0.0) { $0 + $1.calories } / Double(logs14d.count)
        return avgCal - (trendChange14d * kcalPerKg) / 14.0
    }
}
```

- [ ] **Step 4: Run to verify pass**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/AdaptiveAlgorithmServiceTests 2>&1 | tail -10
```

Expected: 3 tests pass.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add AdaptiveAlgorithmService skeleton + Tier-1 TDEE"
```

### Task 1.6: TDEE Tiers 2-4 — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Modify: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Add failing tests**

Append to `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`:
```swift
extension AdaptiveAlgorithmServiceTests {
    // MARK: TDEE Tier 2 (Apple Watch)

    func test_tdee_tier2_sums_basal_and_active() {
        // 14d × 1700 basal + 14d × 500 active → mean = 2200
        let basal = Array(repeating: 1700.0, count: 14)
        let active = Array(repeating: 500.0, count: 14)
        let tdee = AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active)
        XCTAssertEqual(tdee, 2200, accuracy: 0.01)
    }

    func test_tdee_tier2_returns_nil_with_fewer_than_14d() {
        let basal = Array(repeating: 1700.0, count: 13)
        let active = Array(repeating: 500.0, count: 13)
        let tdee = AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active)
        XCTAssertNil(tdee)
    }

    // MARK: TDEE Tier 3 (steps + BMR)

    func test_tdee_tier3_male_8000_steps() {
        // BMR(male, 80kg, 180cm, 30y) = 1780
        // 8000 steps → multiplier 1.50 → TDEE = 2670
        let tdee = AdaptiveAlgorithmService.tdeeFromSteps(
            sex: .male, weightKg: 80, heightCm: 180, ageYears: 30, medianSteps: 8000
        )
        XCTAssertEqual(tdee, 2670, accuracy: 0.01)
    }

    // MARK: TDEE Tier 4 (Mifflin × 1.5 fallback)

    func test_tdee_tier4_male_pure_mifflin_15x() {
        // BMR(male, 80kg, 180cm, 30y) = 1780, × 1.5 = 2670
        let tdee = AdaptiveAlgorithmService.tdeeFallbackMifflin(
            sex: .male, weightKg: 80, heightCm: 180, ageYears: 30
        )
        XCTAssertEqual(tdee, 2670, accuracy: 0.01)
    }
}
```

- [ ] **Step 2: Run to verify failure**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/AdaptiveAlgorithmServiceTests 2>&1 | tail -10
```

Expected: 4 new tests fail with "no such method".

- [ ] **Step 3: Add Tier 2-4 implementations**

Append to `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`:
```swift
extension AdaptiveAlgorithmService {
    /// Tier 2: Apple Watch energy data. Both arrays must have ≥14 daily samples.
    static func tdeeFromHealthKitEnergy(basal14d: [Double], active14d: [Double]) -> Double? {
        guard basal14d.count >= 14, active14d.count >= 14 else { return nil }
        let basalMean = basal14d.suffix(14).reduce(0, +) / 14
        let activeMean = active14d.suffix(14).reduce(0, +) / 14
        return basalMean + activeMean
    }

    /// Tier 3: BMR × step-based multiplier.
    static func tdeeFromSteps(
        sex: Sex, weightKg: Double, heightCm: Double, ageYears: Int, medianSteps: Int
    ) -> Double {
        let bmr = MifflinStJeor.bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, ageYears: ageYears)
        return bmr * StepMultiplier.multiplier(for: medianSteps)
    }

    /// Tier 4: Pure Mifflin × 1.5 generic activity factor.
    static func tdeeFallbackMifflin(
        sex: Sex, weightKg: Double, heightCm: Double, ageYears: Int
    ) -> Double {
        let bmr = MifflinStJeor.bmr(sex: sex, weightKg: weightKg, heightCm: heightCm, ageYears: ageYears)
        return bmr * 1.5
    }
}
```

- [ ] **Step 4: Run to verify pass**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests/AdaptiveAlgorithmServiceTests 2>&1 | tail -10
```

Expected: 7 tests pass.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add TDEE estimation tiers 2-4"
```

### Task 1.7: Confidence gate — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Modify: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Add failing tests**

Append to `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`:
```swift
extension AdaptiveAlgorithmServiceTests {
    // MARK: Confidence gate

    func test_confidence_gate_passes_when_all_three_thresholds_met() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 4, logDaysCount7d: 5, trendStddev7d: 1.0
        )
        XCTAssertEqual(result, .pass)
    }

    func test_confidence_gate_fails_on_few_weighings() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 3, logDaysCount7d: 5, trendStddev7d: 1.0
        )
        XCTAssertEqual(result, .fail(.insufficientWeighings))
    }

    func test_confidence_gate_fails_on_few_log_days() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 4, logDaysCount7d: 4, trendStddev7d: 1.0
        )
        XCTAssertEqual(result, .fail(.insufficientLogDays))
    }

    func test_confidence_gate_fails_on_high_variance() {
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 4, logDaysCount7d: 5, trendStddev7d: 1.6
        )
        XCTAssertEqual(result, .fail(.highVariance))
    }

    func test_confidence_gate_priority_weighings_first() {
        // All three fail — first-failure wins (weighings is checked first)
        let result = AdaptiveAlgorithmService.confidenceGate(
            weighingsCount7d: 0, logDaysCount7d: 0, trendStddev7d: 5.0
        )
        XCTAssertEqual(result, .fail(.insufficientWeighings))
    }
}
```

- [ ] **Step 2: Run to verify failure**

Expected: "Cannot find 'confidenceGate'" (5 fails).

- [ ] **Step 3: Implement**

Append to `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`:
```swift
extension AdaptiveAlgorithmService {
    enum ConfidenceResult: Equatable {
        case pass
        case fail(ReasonCode)
    }

    /// Returns .pass when all three data-quality thresholds are met. On failure, returns
    /// the FIRST failing condition (priority: weighings → log days → variance).
    static func confidenceGate(
        weighingsCount7d: Int,
        logDaysCount7d: Int,
        trendStddev7d: Double?
    ) -> ConfidenceResult {
        if weighingsCount7d < 4 { return .fail(.insufficientWeighings) }
        if logDaysCount7d < 5 { return .fail(.insufficientLogDays) }
        if let stddev = trendStddev7d, stddev >= 1.5 { return .fail(.highVariance) }
        return .pass
    }
}
```

- [ ] **Step 4: Run to verify pass**

Expected: 12 tests pass total.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add confidence-gate function with priority-ordered failure reasons"
```

### Task 1.8: Weekly adjustment math — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Modify: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Add failing tests**

Append to `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`:
```swift
extension AdaptiveAlgorithmServiceTests {
    // MARK: Weekly adjustment

    func test_adjustment_zero_when_on_track() {
        // TDEE 2750, current target 2200, goal -0.5 kg/wk
        // raw_target = 2750 + (-0.5 * 7700)/7 = 2750 - 550 = 2200 → diff = 0
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 2750, currentTarget: 2200, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result.newTarget, 2200, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, 0, accuracy: 0.01)
        XCTAssertFalse(result.multiWeekConvergence)
    }

    func test_adjustment_clamped_at_minus_150() {
        // TDEE 2475 (lag scenario), current target 2200, goal -0.5
        // raw_target = 2475 - 550 = 1925 → diff = -275 → clamped to -150 → new = 2050
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 2475, currentTarget: 2200, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result.newTarget, 2050, accuracy: 0.01)
        XCTAssertEqual(result.adjustment, -150, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_adjustment_clamped_at_plus_150() {
        // Bulking, lagging behind goal: TDEE 3000, current 2200, goal +0.5 kg/wk
        // raw_target = 3000 + 550 = 3550 → diff = +1350 → clamped to +150 → new = 2350
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 3000, currentTarget: 2200, goalRateKgPerWeek: 0.5
        )
        XCTAssertEqual(result.newTarget, 2350, accuracy: 0.01)
        XCTAssertTrue(result.multiWeekConvergence)
    }

    func test_adjustment_quantized_to_25() {
        // TDEE 2520, current target 2200, goal -0.5
        // raw_target = 2520 - 550 = 1970 → diff = -230 → clamp -150 → new = 2050 (already 25-step)
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 2520, currentTarget: 2200, goalRateKgPerWeek: -0.5
        )
        // Verify quantization: result must be divisible by 25
        XCTAssertEqual(result.newTarget.truncatingRemainder(dividingBy: 25), 0, accuracy: 0.01)
    }

    func test_adjustment_quantization_rounds_correctly() {
        // Pick numbers that produce a non-multiple-of-25 raw value
        // TDEE 2530, current target 2213, goal -0.5
        // raw_target = 2530 - 550 = 1980 → diff = -233 → clamp -150 → 2063
        // Quantize: round(2063/25) * 25 = round(82.52) * 25 = 83 * 25 = 2075
        let result = AdaptiveAlgorithmService.computeAdjustment(
            tdeeEstimate: 2530, currentTarget: 2213, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result.newTarget, 2075, accuracy: 0.01)
    }

    func test_quantize_to_25() {
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2050), 2050)
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2061), 2050) // 2061/25 = 82.44 → 82
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2063), 2075) // 2063/25 = 82.52 → 83
        XCTAssertEqual(AdaptiveAlgorithmService.quantizeTo25(2075), 2075)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Expected: 6 fails ("Cannot find 'computeAdjustment'", "Cannot find 'quantizeTo25'").

- [ ] **Step 3: Implement**

Append to `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`:
```swift
extension AdaptiveAlgorithmService {
    static let maxAdjustmentPerWeek: Double = 150
    static let quantizationStep: Double = 25

    struct AdjustmentResult: Equatable {
        let newTarget: Double          // Quantized, clamped
        let adjustment: Double         // Clamped (always in [-150, 150])
        let rawAdjustment: Double      // Pre-clamp
        let multiWeekConvergence: Bool // True if rawAdjustment exceeded cap
    }

    /// Compute weekly target adjustment. Caller passes already-validated TDEE estimate
    /// and current target. Output is always 25-kcal-quantized.
    static func computeAdjustment(
        tdeeEstimate: Double,
        currentTarget: Double,
        goalRateKgPerWeek: Double
    ) -> AdjustmentResult {
        let rawTarget = tdeeEstimate + (goalRateKgPerWeek * kcalPerKg) / 7
        let rawAdjustment = rawTarget - currentTarget
        let clampedAdjustment = max(-maxAdjustmentPerWeek, min(maxAdjustmentPerWeek, rawAdjustment))
        let newTargetUnquantized = currentTarget + clampedAdjustment
        let quantized = quantizeTo25(newTargetUnquantized)
        return AdjustmentResult(
            newTarget: quantized,
            adjustment: quantized - currentTarget,
            rawAdjustment: rawAdjustment,
            multiWeekConvergence: abs(rawAdjustment) > maxAdjustmentPerWeek
        )
    }

    /// Round to nearest 25-kcal step (banker's rounding to nearest, .5 → up).
    static func quantizeTo25(_ value: Double) -> Double {
        return (value / quantizationStep).rounded() * quantizationStep
    }
}
```

- [ ] **Step 4: Run to verify pass**

Expected: 18 tests pass total.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add weekly adjustment math with cap and 25kcal quantization"
```

### Task 1.9: Plateau detection — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Modify: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Add tests**

Append to test file:
```swift
extension AdaptiveAlgorithmServiceTests {
    func test_plateau_false_when_history_under_28d() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: -0.05, mode: .cut, hasFullHistory: false
        )
        XCTAssertFalse(result)
    }

    func test_plateau_false_in_maintain_mode() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: 0.0, mode: .maintain, hasFullHistory: true
        )
        XCTAssertFalse(result)
    }

    func test_plateau_true_when_cut_and_no_movement() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: -0.05, mode: .cut, hasFullHistory: true
        )
        XCTAssertTrue(result)
    }

    func test_plateau_false_when_cut_and_losing() {
        let result = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: -0.4, mode: .cut, hasFullHistory: true
        )
        XCTAssertFalse(result)
    }

    func test_plateau_threshold_exact_boundary() {
        // |trend_change_28d| < 0.1 is plateau; exactly 0.1 is NOT plateau
        let plateau = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: 0.099, mode: .cut, hasFullHistory: true
        )
        let notPlateau = AdaptiveAlgorithmService.isPlateau(
            trendChange28d: 0.1, mode: .cut, hasFullHistory: true
        )
        XCTAssertTrue(plateau)
        XCTAssertFalse(notPlateau)
    }
}
```

- [ ] **Step 2: Verify failure** (5 new fails)

- [ ] **Step 3: Implement**

```swift
extension AdaptiveAlgorithmService {
    /// Plateau = no trend movement over 28d while user is actively cutting/bulking.
    /// Maintain mode never triggers plateau (no movement is the goal).
    static func isPlateau(trendChange28d: Double, mode: GoalMode, hasFullHistory: Bool) -> Bool {
        guard hasFullHistory else { return false }
        guard mode != .maintain else { return false }
        return abs(trendChange28d) < 0.1
    }
}
```

- [ ] **Step 4: Verify pass** (23 tests total)

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add plateau detection (4-week stagnation, non-maintain modes)"
```

### Task 1.10: Forecast computation — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Modify: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Add tests**

```swift
extension AdaptiveAlgorithmServiceTests {
    // MARK: Forecast

    func test_forecast_unavailable_with_short_history() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 80, trend14dAgo: nil, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .historyTooShort)
    }

    func test_forecast_stable_when_rate_near_zero() {
        // trend_today = trend_14d_ago (no movement)
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 80, trend14dAgo: 80, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .trendStable)
    }

    func test_forecast_opposed_when_signs_differ() {
        // Goal -0.5 (cut), but gaining 0.4 kg over 14d → effective_rate = +0.2 kg/wk
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 80.4, trend14dAgo: 80.0, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        XCTAssertEqual(result, .trendOpposed)
    }

    func test_forecast_returns_eta_when_on_track() {
        // trend 80 → 79.16 in 14d (= -0.42/wk), goal -0.5, target 75
        // delta = 80 - 75 = 5, rate = 0.42 → eta = 5/0.42 ≈ 11.9 weeks
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 79.16, trend14dAgo: 80.0, targetWeight: 75, goalRateKgPerWeek: -0.5
        )
        if case .eta(let weeks, _) = result {
            XCTAssertEqual(weeks, 5.0 / 0.42, accuracy: 0.5)
        } else {
            XCTFail("Expected .eta, got \(result)")
        }
    }

    func test_forecast_rate_only_when_no_target_weight() {
        let result = AdaptiveAlgorithmService.computeForecast(
            trendToday: 79.16, trend14dAgo: 80.0, targetWeight: nil, goalRateKgPerWeek: -0.5
        )
        if case .rateOnly(let kgPerWeek) = result {
            XCTAssertEqual(kgPerWeek, -0.42, accuracy: 0.01)
        } else {
            XCTFail("Expected .rateOnly, got \(result)")
        }
    }
}
```

- [ ] **Step 2: Verify failure** (5 new fails)

- [ ] **Step 3: Implement**

```swift
extension AdaptiveAlgorithmService {
    enum Forecast: Equatable {
        case historyTooShort                 // <14d trend
        case trendStable                     // |effective_rate| < 0.05 kg/wk
        case trendOpposed                    // Sign mismatch with goal
        case rateOnly(kgPerWeek: Double)     // No target_weight set
        case eta(weeks: Double, kgPerWeek: Double)
    }

    /// Forecast for display only — uses effective rate (last 14d slope), not goal rate.
    /// Returns .historyTooShort when trend14dAgo is nil.
    static func computeForecast(
        trendToday: Double,
        trend14dAgo: Double?,
        targetWeight: Double?,
        goalRateKgPerWeek: Double
    ) -> Forecast {
        guard let trend14dAgo = trend14dAgo else { return .historyTooShort }
        let effectiveRate = (trendToday - trend14dAgo) / 2.0  // 14d = 2wk

        if abs(effectiveRate) < 0.05 { return .trendStable }
        if effectiveRate.sign != goalRateKgPerWeek.sign && goalRateKgPerWeek != 0 {
            return .trendOpposed
        }

        guard let target = targetWeight else {
            return .rateOnly(kgPerWeek: effectiveRate)
        }

        let weightDelta = abs(trendToday - target)
        let etaWeeks = weightDelta / abs(effectiveRate)
        return .eta(weeks: etaWeeks, kgPerWeek: effectiveRate)
    }
}
```

- [ ] **Step 4: Verify pass** (28 tests total)

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add forecast computation with all edge-case branches"
```

### Task 1.11: TDEE drift detection — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Modify: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Add tests**

```swift
extension AdaptiveAlgorithmServiceTests {
    func test_drift_false_when_within_300() {
        XCTAssertFalse(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: 2275))
        XCTAssertFalse(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: 2200))
    }

    func test_drift_true_when_exceeds_300() {
        XCTAssertTrue(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: 2150))
        XCTAssertTrue(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2200, previous: 2600))
    }

    func test_drift_false_when_no_previous() {
        XCTAssertFalse(AdaptiveAlgorithmService.tdeeDriftDetected(current: 2475, previous: nil))
    }
}
```

- [ ] **Step 2: Verify failure**

- [ ] **Step 3: Implement**

```swift
extension AdaptiveAlgorithmService {
    static let driftThreshold: Double = 300

    /// True when |current − previous| exceeds drift threshold; false when previous is nil.
    static func tdeeDriftDetected(current: Double, previous: Double?) -> Bool {
        guard let previous = previous else { return false }
        return abs(current - previous) > driftThreshold
    }
}
```

- [ ] **Step 4: Verify pass** (31 tests total)

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add TDEE-drift detection helper"
```

### Task 1.12: Statistics aggregation helpers — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Modify: `GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift`

- [ ] **Step 1: Add tests**

```swift
extension AdaptiveAlgorithmServiceTests {
    // MARK: Statistics helpers

    func test_stddev_of_constant_is_zero() {
        XCTAssertEqual(AdaptiveAlgorithmService.standardDeviation([80, 80, 80, 80]), 0, accuracy: 0.001)
    }

    func test_stddev_population() {
        // Population stddev of [78, 80, 82] = sqrt(((-2)² + 0 + 2²)/3) = sqrt(8/3) ≈ 1.633
        let stddev = AdaptiveAlgorithmService.standardDeviation([78, 80, 82])
        XCTAssertEqual(stddev, 1.633, accuracy: 0.01)
    }

    func test_stddev_empty_returns_zero() {
        XCTAssertEqual(AdaptiveAlgorithmService.standardDeviation([]), 0, accuracy: 0.001)
    }

    func test_unique_log_days_counts_distinct_dates() {
        let date1 = TestDates.dateFor(daysAgo: 1)
        let date2 = TestDates.dateFor(daysAgo: 2)
        let logs = [
            LogEntry(foodName: "x", calories: 100, mealType: .breakfast, date: date1),
            LogEntry(foodName: "y", calories: 200, mealType: .lunch, date: date1),  // same day
            LogEntry(foodName: "z", calories: 300, mealType: .dinner, date: date2)
        ]
        XCTAssertEqual(AdaptiveAlgorithmService.uniqueLogDays(logs), 2)
    }
}
```

- [ ] **Step 2: Verify failure**

- [ ] **Step 3: Implement**

```swift
extension AdaptiveAlgorithmService {
    /// Population standard deviation. Returns 0 for empty arrays (avoids NaN propagation).
    static func standardDeviation(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        return variance.squareRoot()
    }

    /// Counts distinct calendar days (start-of-day normalized) in a log array.
    static func uniqueLogDays(_ logs: [LogEntry]) -> Int {
        let calendar = Calendar.current
        let days = Set(logs.map { calendar.startOfDay(for: $0.date) })
        return days.count
    }
}
```

- [ ] **Step 4: Verify pass** (35 tests total)

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/AdaptiveAlgorithmServiceTests.swift
git commit -m "feat: add stddev and unique-log-days helpers for confidence gate"
```

### Task 1.13: Top-level checkin computation — TDD

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`
- Create: `GabrielFuelTests/WeeklyCheckinComputationTests.swift`

- [ ] **Step 1: Write failing tests for the orchestration function**

`GabrielFuelTests/WeeklyCheckinComputationTests.swift`:
```swift
import XCTest
@testable import GabrielFuel

final class WeeklyCheckinComputationTests: XCTestCase {
    /// End-to-end: user is on track → suggestion = currentTarget (no change).
    func test_on_track_user_gets_zero_adjustment() {
        let weighings = makeStableWeighings(
            startWeight: 80.0, dailyChange: -0.0714, // -0.5 kg/wk = -0.0714/day
            count: 30
        )
        let logs = makeStableLogs(perDay: 2200, days: 14)
        let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings,
            logs: logs,
            currentTarget: 2200,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )
        XCTAssertNotNil(suggestion.suggestedTarget)
        XCTAssertEqual(suggestion.suggestedTarget!, 2200, accuracy: 25)
        XCTAssertEqual(suggestion.reasonCode, .trendOnTrack)
    }

    /// Confidence gate trips on too-few weighings.
    func test_insufficient_weighings_blocks_suggestion() {
        let weighings = makeStableWeighings(startWeight: 80.0, dailyChange: 0, count: 10)
            .filter { _ in Bool.random() }.prefix(3) // randomly drop most
        let logs = makeStableLogs(perDay: 2200, days: 14)
        let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: Array(weighings),
            logs: logs,
            currentTarget: 2200,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )
        XCTAssertNil(suggestion.suggestedTarget)
        XCTAssertEqual(suggestion.reasonCode, .insufficientWeighings)
    }

    /// User losing slower than goal → trend lag → reduce kcal.
    func test_trend_lag_reduces_calories() {
        // Losing 0.25 kg/wk, but goal is 0.5 kg/wk → algorithm should suggest reduction
        let weighings = makeStableWeighings(
            startWeight: 80.0, dailyChange: -0.0357, count: 30 // -0.25 kg/wk
        )
        let logs = makeStableLogs(perDay: 2200, days: 14)
        let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
            weighings: weighings,
            logs: logs,
            currentTarget: 2200,
            goalRateKgPerWeek: -0.5,
            mode: .cut
        )
        XCTAssertNotNil(suggestion.suggestedTarget)
        XCTAssertLessThan(suggestion.suggestedTarget!, 2200)
        XCTAssertEqual(suggestion.reasonCode, .trendLag)
    }

    // Helpers
    private func makeStableWeighings(startWeight: Double, dailyChange: Double, count: Int) -> [WeightEntry] {
        (0..<count).map { i in
            WeightEntry(
                weight: startWeight + dailyChange * Double(i),
                date: TestDates.dateFor(daysAgo: count - i)
            )
        }
    }

    private func makeStableLogs(perDay: Double, days: Int) -> [LogEntry] {
        (0..<days).map { i in
            LogEntry(
                foodName: "x", calories: perDay,
                mealType: .breakfast, date: TestDates.dateFor(daysAgo: days - i)
            )
        }
    }
}
```

- [ ] **Step 2: Verify failure** (3 fails: "Cannot find 'computeWeeklyCheckin'")

- [ ] **Step 3: Implement orchestrator**

Append to `GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift`:
```swift
extension AdaptiveAlgorithmService {
    /// Top-level orchestrator. Pulls in raw data, runs confidence gate, computes
    /// adjustment, attaches reason code. Caller passes already-fetched arrays —
    /// the function is still pure.
    static func computeWeeklyCheckin(
        weighings: [WeightEntry],
        logs: [LogEntry],
        currentTarget: Double,
        goalRateKgPerWeek: Double,
        mode: GoalMode
    ) -> AdjustmentSuggestion {
        let calendar = Calendar.current
        let today = Date()
        let cutoff7d = calendar.date(byAdding: .day, value: -7, to: today)!
        let cutoff14d = calendar.date(byAdding: .day, value: -14, to: today)!

        // Slice the windows
        let weighings7d = weighings.filter { $0.date >= cutoff7d }
        let logs14d = logs.filter { $0.date >= cutoff14d }
        let weighings7dValues = weighings7d.map(\.weight)
        let logDays7d = uniqueLogDays(logs.filter { $0.date >= cutoff7d })
        let stddev7d = standardDeviation(weighings7dValues)

        // Compute trend points and find 14d-ago value
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend
        let trendAt14dAgo = trendPoints.last(where: { $0.date <= cutoff14d })?.trend
        let trendChange14d: Double? = (trendToday != nil && trendAt14dAgo != nil)
            ? (trendToday! - trendAt14dAgo!) : nil

        let snapshot = DataSnapshot(
            trendWeight: trendToday,
            trendChange14d: trendChange14d,
            avgCaloriesLogged14d: logs14d.isEmpty ? nil : logs14d.reduce(0.0) { $0 + $1.calories } / Double(logs14d.count),
            tdeeEstimate: nil,  // computed below
            weighingsCount7d: weighings7d.count,
            logDaysCount7d: logDays7d,
            trendStddev7d: weighings7dValues.count >= 2 ? stddev7d : nil
        )

        // Confidence gate
        let gate = confidenceGate(
            weighingsCount7d: weighings7d.count,
            logDaysCount7d: logDays7d,
            trendStddev7d: snapshot.trendStddev7d
        )
        if case .fail(let reason) = gate {
            return AdjustmentSuggestion(
                suggestedTarget: nil,
                oldTarget: currentTarget,
                kcalDiff: nil,
                reasonCode: reason,
                multiWeekConvergence: false,
                dataSnapshot: snapshot
            )
        }

        // TDEE Tier 1 (caller is responsible for falling back to Tiers 2-4 during onboarding only;
        // weekly check-in always uses Tier 1 once the gate passes since weighings ≥4 + logs ≥5 + 14d window).
        guard let tdeeEstimate = tdeeFromUserData(logs14d: logs14d, trendChange14d: trendChange14d ?? 0) else {
            return AdjustmentSuggestion(
                suggestedTarget: nil, oldTarget: currentTarget, kcalDiff: nil,
                reasonCode: .insufficientLogDays,
                multiWeekConvergence: false, dataSnapshot: snapshot
            )
        }

        let snapshotWithTDEE = DataSnapshot(
            trendWeight: snapshot.trendWeight,
            trendChange14d: snapshot.trendChange14d,
            avgCaloriesLogged14d: snapshot.avgCaloriesLogged14d,
            tdeeEstimate: tdeeEstimate,
            weighingsCount7d: snapshot.weighingsCount7d,
            logDaysCount7d: snapshot.logDaysCount7d,
            trendStddev7d: snapshot.trendStddev7d
        )

        // Compute adjustment
        let adj = computeAdjustment(
            tdeeEstimate: tdeeEstimate,
            currentTarget: currentTarget,
            goalRateKgPerWeek: goalRateKgPerWeek
        )

        // Reason code: classify based on rawAdjustment direction & magnitude
        let reason: ReasonCode = {
            if abs(adj.rawAdjustment) < 25 { return .trendOnTrack }
            if adj.rawAdjustment < 0 { return .trendLag }    // need less kcal → losing too slow
            return .trendOverpace                              // need more kcal → losing too fast
        }()

        return AdjustmentSuggestion(
            suggestedTarget: adj.newTarget,
            oldTarget: currentTarget,
            kcalDiff: adj.adjustment,
            reasonCode: reason,
            multiWeekConvergence: adj.multiWeekConvergence,
            dataSnapshot: snapshotWithTDEE
        )
    }
}
```

- [ ] **Step 4: Verify pass** (38 tests total)

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/AdaptiveAlgorithmService.swift GabrielFuelTests/WeeklyCheckinComputationTests.swift
git commit -m "feat: add top-level computeWeeklyCheckin orchestrator with reason classification"
```

---

## Wave 2 — Data Models

### Task 2.1: WeeklyCheckin SwiftData model

**Files:**
- Create: `GabrielFuel/GabrielFuel/Models/WeeklyCheckin.swift`
- Modify: `GabrielFuel/GabrielFuel/GabrielFuelApp.swift` (register schema)

- [ ] **Step 1: Create the model**

`GabrielFuel/GabrielFuel/Models/WeeklyCheckin.swift`:
```swift
import Foundation
import SwiftData

/// Audit trail of every weekly adjustment recommendation. One row per Sunday (uniqueness
/// enforced by application logic, not DB constraint — SwiftData lacks unique indexes in
/// iOS 17). Includes a snapshot of the underlying data for "why this number?" UI and for
/// next week's TDEE drift detection.
@Model
class WeeklyCheckin {
    var id: UUID
    /// Sunday of the week this check-in covers (start-of-day normalized).
    var date: Date
    var statusRaw: String
    var oldTarget: Double
    var suggestedTarget: Double?
    var appliedTarget: Double?
    var reasonCodeRaw: String

    // Data snapshot (for audit trail + drift detection)
    var trendWeight: Double?
    var trendChange14d: Double?
    var avgCaloriesLogged14d: Double?
    var tdeeEstimate: Double?
    var weighingsCount7d: Int
    var logDaysCount7d: Int
    var trendStddev7d: Double?

    var createdAt: Date

    var status: CheckinStatus {
        get { CheckinStatus(rawValue: statusRaw) ?? .ignored }
        set { statusRaw = newValue.rawValue }
    }

    var reasonCode: ReasonCode {
        get { ReasonCode(rawValue: reasonCodeRaw) ?? .trendOnTrack }
        set { reasonCodeRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        date: Date,
        status: CheckinStatus,
        oldTarget: Double,
        suggestedTarget: Double? = nil,
        appliedTarget: Double? = nil,
        reasonCode: ReasonCode,
        trendWeight: Double? = nil,
        trendChange14d: Double? = nil,
        avgCaloriesLogged14d: Double? = nil,
        tdeeEstimate: Double? = nil,
        weighingsCount7d: Int = 0,
        logDaysCount7d: Int = 0,
        trendStddev7d: Double? = nil
    ) {
        self.id = id
        self.date = Calendar.current.startOfDay(for: date)
        self.statusRaw = status.rawValue
        self.oldTarget = oldTarget
        self.suggestedTarget = suggestedTarget
        self.appliedTarget = appliedTarget
        self.reasonCodeRaw = reasonCode.rawValue
        self.trendWeight = trendWeight
        self.trendChange14d = trendChange14d
        self.avgCaloriesLogged14d = avgCaloriesLogged14d
        self.tdeeEstimate = tdeeEstimate
        self.weighingsCount7d = weighingsCount7d
        self.logDaysCount7d = logDaysCount7d
        self.trendStddev7d = trendStddev7d
        self.createdAt = Date()
    }
}
```

- [ ] **Step 2: Register the model in the schema**

Modify `GabrielFuel/GabrielFuel/GabrielFuelApp.swift`. Find the `.modelContainer(for:)` call (or `Schema(...)` declaration) and add `WeeklyCheckin.self` to the array. Example:

```swift
// Before:
.modelContainer(for: [FoodItem.self, LogEntry.self, WeightEntry.self, UserSettings.self])

// After:
.modelContainer(for: [FoodItem.self, LogEntry.self, WeightEntry.self, UserSettings.self, WeeklyCheckin.self])
```

- [ ] **Step 3: Build to verify**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 4: Commit**

```bash
git add GabrielFuel/GabrielFuel/Models/WeeklyCheckin.swift GabrielFuel/GabrielFuel/GabrielFuelApp.swift
git commit -m "feat: add WeeklyCheckin SwiftData model + schema registration"
```

### Task 2.2: Extend UserSettings

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Models/UserSettings.swift`

- [ ] **Step 1: Add adaptive fields**

Replace `GabrielFuel/GabrielFuel/Models/UserSettings.swift` with:
```swift
import Foundation
import SwiftData

/// Singleton settings record. The app always reads `settings.first` and inserts a default
/// instance if none exists. Goals are optional — nil means "no target set" and hides
/// goal indicators in the UI rather than showing 0.
@Model
class UserSettings {
    var id: UUID
    /// Daily calorie target in kcal. Default 2000. Always reflects the *currently active*
    /// goal — when adaptive mode is on, this is the latest accepted recommendation.
    var dailyCalorieGoal: Double
    var proteinGoal: Double?
    var carbsGoal: Double?
    var fatGoal: Double?
    /// When true, all calorie displays switch from kcal to kJ (×4.184).
    var useKilojoules: Bool
    var healthKitSyncEnabled: Bool
    var healthKitLastSync: Date?

    // MARK: Adaptive mode (Phase 2)

    /// Master switch. When false, all adaptive-related fields are inert; static behavior preserved.
    var adaptiveModeEnabled: Bool

    // Demographics (Tier 2 onboarding) — all nil when adaptive mode never activated
    var sexRaw: String?       // Codable enum stored as raw string
    var birthYear: Int?
    var heightCm: Double?

    // Goal definition
    var goalModeRaw: String?
    var weeklyRateKg: Double? // Negative for cut, 0 for maintain, positive for bulk
    var targetWeightKg: Double?

    // TDEE state (computed at activation; recalibrated per check-in)
    var initialTDEE: Double?
    var tdeeSourceRaw: String?
    var tdeeLastRecalibratedAt: Date?

    // Last static target before switching to adaptive (for clean revert on toggle off)
    var lastStaticGoal: Double?

    var sex: Sex? {
        get { sexRaw.flatMap(Sex.init) }
        set { sexRaw = newValue?.rawValue }
    }
    var goalMode: GoalMode? {
        get { goalModeRaw.flatMap(GoalMode.init) }
        set { goalModeRaw = newValue?.rawValue }
    }
    var tdeeSource: TDEESource? {
        get { tdeeSourceRaw.flatMap(TDEESource.init) }
        set { tdeeSourceRaw = newValue?.rawValue }
    }

    init(
        id: UUID = UUID(),
        dailyCalorieGoal: Double = 2000,
        proteinGoal: Double? = nil,
        carbsGoal: Double? = nil,
        fatGoal: Double? = nil,
        useKilojoules: Bool = false,
        healthKitSyncEnabled: Bool = false,
        adaptiveModeEnabled: Bool = false
    ) {
        self.id = id
        self.dailyCalorieGoal = dailyCalorieGoal
        self.proteinGoal = proteinGoal
        self.carbsGoal = carbsGoal
        self.fatGoal = fatGoal
        self.useKilojoules = useKilojoules
        self.healthKitSyncEnabled = healthKitSyncEnabled
        self.adaptiveModeEnabled = adaptiveModeEnabled
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED` (existing UserSettings init signature still works because all new params are optional or have defaults).

- [ ] **Step 3: Run all tests**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests 2>&1 | tail -10
```

Expected: 38 tests pass (no regressions).

- [ ] **Step 4: Commit**

```bash
git add GabrielFuel/GabrielFuel/Models/UserSettings.swift
git commit -m "feat: extend UserSettings with adaptive-mode fields"
```

---

## Wave 3 — HealthKit Extensions

### Task 3.1: HealthKit basal-energy + aggregation helpers

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Services/HealthKitService.swift`

- [ ] **Step 1: Add `basalEnergyBurned` to read types**

In `HealthKitService.swift`, modify `readTypes`:

```swift
private var readTypes: Set<HKObjectType> {
    [
        HKQuantityType(.bodyMass),
        HKQuantityType(.stepCount),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.basalEnergyBurned)   // NEW for Phase 2 Tier 2 TDEE
    ]
}
```

- [ ] **Step 2: Add aggregation methods**

Append to `HealthKitService.swift`:
```swift
extension HealthKitService {
    /// Returns daily-summed values of `quantityType` for the last `days` days.
    /// Days with no samples produce a 0 entry. Returns empty when HealthKit is unavailable
    /// or query fails — caller falls back to a lower TDEE tier.
    func dailySums(of quantityType: HKQuantityTypeIdentifier, days: Int, unit: HKUnit) async -> [Double] {
        guard isAvailable else { return [] }
        let type = HKQuantityType(quantityType)
        let calendar = Calendar.current
        let endDate = calendar.startOfDay(for: Date())
        guard let startDate = calendar.date(byAdding: .day, value: -days, to: endDate) else { return [] }

        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        do {
            let samples = try await descriptor.result(for: store)
            // Bucket by day
            var perDay: [Date: Double] = [:]
            for sample in samples {
                let day = calendar.startOfDay(for: sample.startDate)
                perDay[day, default: 0] += sample.quantity.doubleValue(for: unit)
            }
            // Build dense array: one entry per day
            return (0..<days).map { offset in
                let date = calendar.date(byAdding: .day, value: offset, to: startDate)!
                return perDay[calendar.startOfDay(for: date)] ?? 0
            }
        } catch {
            return []
        }
    }

    /// Convenience: 14-day basal energy in kcal/day.
    func basalEnergy14d() async -> [Double] {
        await dailySums(of: .basalEnergyBurned, days: 14, unit: .kilocalorie())
    }

    /// Convenience: 14-day active energy in kcal/day.
    func activeEnergy14d() async -> [Double] {
        await dailySums(of: .activeEnergyBurned, days: 14, unit: .kilocalorie())
    }

    /// Median of last 14 days of step counts. Returns 0 when no data.
    func medianSteps14d() async -> Int {
        let arr = await dailySums(of: .stepCount, days: 14, unit: .count())
        guard !arr.isEmpty else { return 0 }
        let sorted = arr.sorted()
        return Int(sorted[sorted.count / 2])
    }
}
```

- [ ] **Step 3: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 4: Commit**

```bash
git add GabrielFuel/GabrielFuel/Services/HealthKitService.swift
git commit -m "feat: extend HealthKitService with basalEnergy + dailySums aggregation"
```

---

## Wave 4 — Settings + Onboarding UI

### Task 4.1: Tier-1 onboarding sheet

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier1View.swift`

- [ ] **Step 1: Create the view**

```swift
import SwiftUI
import SwiftData

/// Single-sheet onboarding for users with sufficient existing data (≥14d logs + ≥5 weighings).
/// Captures only Mode/Rate/Target — TDEE is computed from existing data on save.
struct AdaptiveOnboardingTier1View: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    @Query private var weighings: [WeightEntry]
    @Query private var logs: [LogEntry]

    @State private var mode: GoalMode = .cut
    @State private var rate: Double = -0.5
    @State private var hasTargetWeight: Bool = false
    @State private var targetWeight: Double = 75

    var rateRange: ClosedRange<Double> {
        switch mode {
        case .cut: return -1.0 ... -0.1
        case .maintain: return 0...0
        case .bulk: return 0.1 ... 0.5
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Modus") {
                    Picker("Ziel", selection: $mode) {
                        ForEach(GoalMode.allCases, id: \.self) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) { _, newMode in
                        switch newMode {
                        case .cut: rate = -0.5
                        case .maintain: rate = 0
                        case .bulk: rate = 0.25
                        }
                    }
                }

                if mode != .maintain {
                    Section("Rate") {
                        HStack {
                            Text(String(format: "%.2f kg/Woche", rate))
                                .monospacedDigit()
                            Spacer()
                        }
                        Slider(value: $rate, in: rateRange, step: 0.05)
                    }
                }

                Section("Zielgewicht (optional)") {
                    Toggle("Zielgewicht festlegen", isOn: $hasTargetWeight)
                    if hasTargetWeight {
                        HStack {
                            TextField("75", value: $targetWeight, format: .number)
                                .keyboardType(.decimalPad)
                            Text("kg").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Adaptiver Modus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aktivieren") {
                        activate()
                        dismiss()
                    }
                }
            }
        }
    }

    private func activate() {
        // Compute Tier-1 TDEE from existing data
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
        let logs14d = logs.filter { $0.date >= cutoff14d }
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend ?? 0
        let trend14dAgo = trendPoints.last(where: { $0.date <= cutoff14d })?.trend ?? trendToday
        let tdee = AdaptiveAlgorithmService.tdeeFromUserData(
            logs14d: logs14d,
            trendChange14d: trendToday - trend14dAgo
        )

        settings.adaptiveModeEnabled = true
        settings.goalMode = mode
        settings.weeklyRateKg = rate
        settings.targetWeightKg = hasTargetWeight ? targetWeight : nil
        settings.lastStaticGoal = settings.dailyCalorieGoal
        settings.initialTDEE = tdee
        settings.tdeeSource = .userData
        settings.tdeeLastRecalibratedAt = Date()

        // Initial daily target = TDEE adjusted for goal rate
        if let tdee = tdee {
            let initialTarget = tdee + (rate * AdaptiveAlgorithmService.kcalPerKg) / 7
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.quantizeTo25(initialTarget)
        }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier1View.swift
git commit -m "feat: add Tier-1 adaptive onboarding sheet"
```

### Task 4.2: Tier-2 onboarding (demographics + goal)

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier2View.swift`

- [ ] **Step 1: Create**

```swift
import SwiftUI
import SwiftData

/// Multi-step onboarding for new users without sufficient existing data.
/// Step 1: demographics. Step 2: HealthKit permission prompt. Step 3: goal definition.
struct AdaptiveOnboardingTier2View: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var weighings: [WeightEntry]

    @State private var step: Int = 0

    @State private var sex: Sex = .male
    @State private var birthYear: Int = 1990
    @State private var heightCm: Double = 175

    @State private var mode: GoalMode = .cut
    @State private var rate: Double = -0.5
    @State private var hasTargetWeight: Bool = false
    @State private var targetWeight: Double = 75

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case 0: demographicsView
                case 1: healthKitPromptView
                case 2: goalView
                default: EmptyView()
                }
            }
            .navigationTitle("Adaptiver Modus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
    }

    private var demographicsView: some View {
        Form {
            Section("Über dich") {
                Picker("Geschlecht", selection: $sex) {
                    Text("Männlich").tag(Sex.male)
                    Text("Weiblich").tag(Sex.female)
                }
                Stepper(value: $birthYear, in: 1900...currentYear) {
                    Text("Geburtsjahr: \(birthYear)").monospacedDigit()
                }
                HStack {
                    Text("Größe")
                    Spacer()
                    TextField("175", value: $heightCm, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                    Text("cm").foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Weiter") { step = 1 }
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var healthKitPromptView: some View {
        VStack(spacing: 24) {
            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 64))
                .foregroundStyle(.red)
            Text("Apple Health verbessert die Genauigkeit")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("Mit Apple Health-Zugriff kann ich deinen Energieumsatz präzise schätzen, statt zu raten. Auch wenn du den Adaptiv-Modus später wechselst, hilft es überall in der App.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            Spacer()
            Button("Apple Health verbinden") {
                Task { await connectHealthKit() }
            }
            .buttonStyle(.borderedProminent)
            Button("Ohne Apple Health fortfahren") {
                step = 2
            }
            .padding(.bottom)
        }
        .padding()
    }

    private var goalView: some View {
        Form {
            Section("Modus") {
                Picker("Ziel", selection: $mode) {
                    ForEach(GoalMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: mode) { _, m in
                    switch m {
                    case .cut: rate = -0.5
                    case .maintain: rate = 0
                    case .bulk: rate = 0.25
                    }
                }
            }
            if mode != .maintain {
                Section("Rate") {
                    HStack {
                        Text(String(format: "%.2f kg/Woche", rate)).monospacedDigit()
                    }
                    Slider(value: $rate, in: rateRange, step: 0.05)
                }
            }
            Section("Zielgewicht (optional)") {
                Toggle("Zielgewicht festlegen", isOn: $hasTargetWeight)
                if hasTargetWeight {
                    HStack {
                        TextField("75", value: $targetWeight, format: .number)
                            .keyboardType(.decimalPad)
                        Text("kg").foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button("Aktivieren") {
                    Task { await activate() }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var rateRange: ClosedRange<Double> {
        switch mode {
        case .cut: return -1.0 ... -0.1
        case .maintain: return 0...0
        case .bulk: return 0.1 ... 0.5
        }
    }

    private func connectHealthKit() async {
        do {
            try await healthKitService.requestAuthorization()
        } catch {
            // Permission denied is fine — Tier 4 fallback still works
        }
        step = 2
    }

    private func activate() async {
        let age = MifflinStJeor.ageInYears(birthYear: birthYear)

        // Determine the highest-tier TDEE we can compute
        let basal = await healthKitService.basalEnergy14d()
        let active = await healthKitService.activeEnergy14d()
        var tdee: Double = 0
        var tdeeSource: TDEESource = .mifflin

        let weight = weighings.last?.weight ?? 75 // fallback if no weighing exists yet

        if let healthKitTDEE = AdaptiveAlgorithmService.tdeeFromHealthKitEnergy(basal14d: basal, active14d: active) {
            tdee = healthKitTDEE
            tdeeSource = .healthKitEnergy
        } else {
            let medianSteps = await healthKitService.medianSteps14d()
            if medianSteps > 0 {
                tdee = AdaptiveAlgorithmService.tdeeFromSteps(
                    sex: sex, weightKg: weight, heightCm: heightCm, ageYears: age, medianSteps: medianSteps
                )
                tdeeSource = .healthKitSteps
            } else {
                tdee = AdaptiveAlgorithmService.tdeeFallbackMifflin(
                    sex: sex, weightKg: weight, heightCm: heightCm, ageYears: age
                )
                tdeeSource = .mifflin
            }
        }

        await MainActor.run {
            settings.adaptiveModeEnabled = true
            settings.sex = sex
            settings.birthYear = birthYear
            settings.heightCm = heightCm
            settings.goalMode = mode
            settings.weeklyRateKg = rate
            settings.targetWeightKg = hasTargetWeight ? targetWeight : nil
            settings.lastStaticGoal = settings.dailyCalorieGoal
            settings.initialTDEE = tdee
            settings.tdeeSource = tdeeSource
            settings.tdeeLastRecalibratedAt = Date()

            let initialTarget = tdee + (rate * AdaptiveAlgorithmService.kcalPerKg) / 7
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.quantizeTo25(initialTarget)

            dismiss()
        }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Settings/AdaptiveOnboardingTier2View.swift
git commit -m "feat: add Tier-2 adaptive onboarding with demographics + HealthKit prompt"
```

### Task 4.3: CalorieGoalDetailSheet (Pattern 1)

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Settings/CalorieGoalDetailSheet.swift`

- [ ] **Step 1: Create the sheet**

```swift
import SwiftUI
import SwiftData

/// Detail sheet for the mutating calorie-goal row in Settings (spec §8.3 Pattern 1).
/// Combines: static/adaptive toggle, current goal display, adaptive parameters,
/// audit-trail link, and re-setup access.
struct CalorieGoalDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    @Query private var weighings: [WeightEntry]
    @Query private var logs: [LogEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    @State private var showOnboarding = false
    @State private var showAdjustmentHistory = false

    /// Tier 1 (≥14d logs + ≥5 weighings) → single-sheet; otherwise → multi-step
    private var useTier1Onboarding: Bool {
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
        let logsIn14d = logs.filter { $0.date >= cutoff14d }
        let logDays = AdaptiveAlgorithmService.uniqueLogDays(logsIn14d)
        return logDays >= 14 && weighings.count >= 5
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Modus", selection: Binding(
                        get: { settings.adaptiveModeEnabled ? "adaptive" : "static" },
                        set: { newValue in
                            if newValue == "adaptive" {
                                showOnboarding = true
                            } else {
                                deactivateAdaptive()
                            }
                        }
                    )) {
                        Text("Statisch").tag("static")
                        Text("Adaptiv").tag("adaptive")
                    }
                    .pickerStyle(.segmented)
                }

                if settings.adaptiveModeEnabled {
                    adaptiveSection
                } else {
                    staticSection
                }
            }
            .navigationTitle("Kalorienziel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .sheet(isPresented: $showOnboarding) {
                if useTier1Onboarding {
                    AdaptiveOnboardingTier1View(settings: settings)
                } else {
                    AdaptiveOnboardingTier2View(settings: settings)
                }
            }
            .sheet(isPresented: $showAdjustmentHistory) {
                AllAdjustmentsView()
            }
        }
    }

    @ViewBuilder
    private var staticSection: some View {
        Section("Tagesziel") {
            HStack {
                Text("Kalorien")
                Spacer()
                TextField("2000", value: Binding(
                    get: { settings.dailyCalorieGoal },
                    set: { settings.dailyCalorieGoal = $0 }
                ), format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                Text("kcal").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var adaptiveSection: some View {
        Section {
            row("Aktuelles Ziel", "\(Int(settings.dailyCalorieGoal)) kcal")
            row("Modus", settings.goalMode?.displayName ?? "—")
            row("Rate", String(format: "%.2f kg/Woche", settings.weeklyRateKg ?? 0))
            row("Zielgewicht", settings.targetWeightKg.map { String(format: "%.1f kg", $0) } ?? "—")
            HStack {
                Text("TDEE-Quelle")
                Spacer()
                Text(settings.tdeeSource?.displayName ?? "—")
                    .foregroundStyle(.secondary)
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            row("Letzter Check-in", lastCheckinText)
            Button(action: { showAdjustmentHistory = true }) {
                HStack {
                    Text("Anpassungsverlauf")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
        }
        Section {
            Button("Setup neu starten") { showOnboarding = true }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }

    private var lastCheckinText: String {
        guard let last = checkins.first else { return "—" }
        let days = Calendar.current.dateComponents([.day], from: last.date, to: Date()).day ?? 0
        if days == 0 { return "heute" }
        if days == 1 { return "gestern" }
        return "vor \(days) Tagen"
    }

    private func deactivateAdaptive() {
        settings.adaptiveModeEnabled = false
        // Restore last static goal if we have it; otherwise keep current adaptive value as static
        if let lastStatic = settings.lastStaticGoal {
            settings.dailyCalorieGoal = lastStatic
        }
        // Clear adaptive state to avoid stale data when re-activating later
        settings.tdeeLastRecalibratedAt = nil
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: Will fail because `AllAdjustmentsView` doesn't exist yet. Stub it temporarily.

- [ ] **Step 3: Add temporary AllAdjustmentsView stub**

`GabrielFuel/GabrielFuel/Views/Stats/AllAdjustmentsView.swift` (placeholder; implemented properly in Task 6.3):
```swift
import SwiftUI

struct AllAdjustmentsView: View {
    var body: some View {
        Text("Anpassungsverlauf — kommt in Task 6.3")
    }
}
```

- [ ] **Step 4: Build again**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Settings/CalorieGoalDetailSheet.swift GabrielFuel/GabrielFuel/Views/Stats/AllAdjustmentsView.swift
git commit -m "feat: add CalorieGoalDetailSheet (static/adaptive toggle + adaptive overview)"
```

### Task 4.4: Replace static kcal row in SettingsView

**Context:** Existing `SettingsView.swift` has the "Tagesziel" Section as the FIRST Section in the Form (lines 25-38). It contains an HStack with a TextField for direct kcal entry. We replace it with a Button that opens the new detail sheet, conditionally formatting the right-side label based on `adaptiveModeEnabled`.

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift`

- [ ] **Step 1: Add `showGoalSheet` state**

Just below the existing `@State private var syncStatus: String = ""` (line 13), add:

```swift
    @State private var showGoalSheet = false
```

- [ ] **Step 2: Replace the "Tagesziel" Section**

Replace the entire existing "Tagesziel" Section (lines 25-38, the block starting with `Section("Tagesziel") {` and ending with the closing `}` before `Section("Makro-Ziele (optional)")`) with:

```swift
                Section("Tagesziel") {
                    Button(action: { showGoalSheet = true }) {
                        HStack {
                            if currentSettings.adaptiveModeEnabled {
                                Text("Kalorienziel")
                                Spacer()
                                Text("\(Int(currentSettings.dailyCalorieGoal)) · Adaptiv")
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Tägliches Kalorienziel")
                                Spacer()
                                Text("\(Int(currentSettings.dailyCalorieGoal)) kcal")
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
```

- [ ] **Step 3: Add the sheet binding**

Find the `.navigationTitle("Einstellungen")` line on the Form (or whatever navigation title call exists). Just BEFORE it, add:

```swift
            .sheet(isPresented: $showGoalSheet) {
                CalorieGoalDetailSheet(settings: currentSettings)
            }
```

If `.navigationTitle(...)` is not present, add the `.sheet` modifier just after the closing `}` of the `Form { ... }` block.

- [ ] **Step 4: Build**

```bash
cd /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Settings/SettingsView.swift
git commit -m "refactor: replace static kcal row in Settings with mutating goal row"
```

---

## Wave 5 — Home UI

### Task 5.1: ForecastCard

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Home/ForecastCard.swift`

- [ ] **Step 1: Create the card**

```swift
import SwiftUI
import SwiftData

/// Passive forecast display below the calorie ring on Home. Updates whenever a new
/// weighing arrives — no user action required. Hidden when adaptive mode is disabled.
struct ForecastCard: View {
    @Query private var weighings: [WeightEntry]
    let settings: UserSettings

    private var forecast: AdaptiveAlgorithmService.Forecast {
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: weighings)
        let trendToday = trendPoints.last?.trend
        let cutoff14d = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
        let trend14dAgo = trendPoints.last(where: { $0.date <= cutoff14d })?.trend

        guard let trendToday = trendToday,
              let goalRate = settings.weeklyRateKg else {
            return .historyTooShort
        }
        return AdaptiveAlgorithmService.computeForecast(
            trendToday: trendToday,
            trend14dAgo: trend14dAgo,
            targetWeight: settings.targetWeightKg,
            goalRateKgPerWeek: goalRate
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(.blue)
                Text("Forecast").font(.headline)
            }
            content
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var content: some View {
        switch forecast {
        case .historyTooShort:
            Text("Forecast verfügbar nach 14 Tagen Trend-Daten.")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        case .trendStable:
            Text("Trend stabil — Empfehlung steht aus.")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        case .trendOpposed:
            Text("Trend gegenläufig — Anpassung beim nächsten Check-in.")
                .foregroundStyle(.orange)
                .font(.subheadline)
        case .rateOnly(let kgPerWeek):
            Text(String(format: "Trend: %.2f kg/Woche", kgPerWeek))
                .font(.subheadline)
        case .eta(let weeks, let kgPerWeek):
            VStack(alignment: .leading, spacing: 4) {
                if let target = settings.targetWeightKg {
                    Text(String(format: "Bei aktuellem Trend: %.0f kg in ≈ %.1f Wochen", target, weeks))
                        .font(.subheadline)
                }
                Text(String(format: "Trend: %.2f kg/Woche · ETA: %@", kgPerWeek, etaDateString(weeks: weeks)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func etaDateString(weeks: Double) -> String {
        let date = Date().addingTimeInterval(weeks * 7 * 86_400)
        let formatter = DateFormatter()
        formatter.dateFormat = "d. MMM"
        formatter.locale = Locale(identifier: "de_DE")
        return formatter.string(from: date)
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Home/ForecastCard.swift
git commit -m "feat: add ForecastCard for Home (passive trend display)"
```

### Task 5.2: WeeklyCheckinCard + actions

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCard.swift`
- Create: `GabrielFuel/GabrielFuel/Views/Home/EditTargetSheet.swift`

- [ ] **Step 1: Create EditTargetSheet first (used by checkin card)**

`GabrielFuel/GabrielFuel/Views/Home/EditTargetSheet.swift`:
```swift
import SwiftUI

/// Modal allowing the user to override the suggested target. Quantizes the entered
/// value to 25-kcal steps before persisting (spec §7.3).
struct EditTargetSheet: View {
    @Environment(\.dismiss) private var dismiss
    let suggested: Double
    let onSave: (Double) -> Void

    @State private var entered: Double

    init(suggested: Double, onSave: @escaping (Double) -> Void) {
        self.suggested = suggested
        self.onSave = onSave
        self._entered = State(initialValue: suggested)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Vorgeschlagen") {
                    Text("\(Int(suggested)) kcal").foregroundStyle(.secondary)
                }
                Section("Dein Ziel") {
                    HStack {
                        TextField("kcal", value: $entered, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                        Text("kcal").foregroundStyle(.secondary)
                    }
                    Text("Wird auf 25 kcal-Schritte gerundet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ziel anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        onSave(AdaptiveAlgorithmService.quantizeTo25(entered))
                        dismiss()
                    }
                }
            }
        }
    }
}
```

- [ ] **Step 2: Create WeeklyCheckinCard**

`GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCard.swift`:
```swift
import SwiftUI
import SwiftData

/// Active card that surfaces the weekly check-in. Persists on Home until the user
/// taps Apply / Edit / Skip. Visible only on Sundays (or later if not yet acted on).
struct WeeklyCheckinCard: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: UserSettings
    let suggestion: AdjustmentSuggestion
    @State private var showEditSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(.green)
                Text("Wöchentlicher Check-in").font(.headline)
            }

            if let suggested = suggestion.suggestedTarget {
                Text("Empfohlen: \(Int(suggested)) kcal")
                    .font(.title3.bold())
                if let diff = suggestion.kcalDiff {
                    Text(diff >= 0 ? "+\(Int(diff)) kcal" : "\(Int(diff)) kcal")
                        .foregroundStyle(diff >= 0 ? .green : .orange)
                }
                if suggestion.multiWeekConvergence {
                    Text("Vollständige Anpassung über ~\(Int((abs(diff(suggestion)) / 150).rounded(.up))) Wochen")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(reasonText(for: suggestion.reasonCode))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Divider()
                HStack(spacing: 12) {
                    Button("Übernehmen") { apply(suggested) }
                        .buttonStyle(.borderedProminent)
                    Button("Editieren") { showEditSheet = true }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Skip") { skip() }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                }
            } else {
                // Confidence gate failed
                Text(reasonText(for: suggestion.reasonCode))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showEditSheet) {
            EditTargetSheet(suggested: suggestion.suggestedTarget ?? settings.dailyCalorieGoal) { newValue in
                applyEdited(newValue)
            }
        }
    }

    private func diff(_ s: AdjustmentSuggestion) -> Double {
        s.kcalDiff ?? 0
    }

    private func reasonText(for code: ReasonCode) -> String {
        switch code {
        case .trendOnTrack: return "Du bist im Plan. Keine Anpassung nötig."
        case .trendLag: return "Trend langsamer als geplant — Empfehlung: Defizit erhöhen."
        case .trendOverpace: return "Trend schneller als geplant — Empfehlung: Defizit verringern."
        case .trendOpposed: return "Trend gegenläufig zum Ziel — Empfehlung beim nächsten Check-in."
        case .plateau: return "Plateau seit 4 Wochen. Erwäge Re-Feed-Woche oder TDEE-Recalibration."
        case .insufficientWeighings:
            return "Bitte wiege dich häufiger — \(suggestion.dataSnapshot.weighingsCount7d) von 4 nötigen Messungen."
        case .insufficientLogDays:
            return "Logge an mehr Tagen — aktuell \(suggestion.dataSnapshot.logDaysCount7d) von 5 nötigen Tagen."
        case .highVariance:
            return "Hohe Schwankung in den Wiegungen — warte bis Trend stabilisiert (möglicher Wasser-Spike)."
        case .userSkipped: return "Diese Woche übersprungen."
        case .userEdited: return "Manuell angepasst."
        }
    }

    private func apply(_ value: Double) {
        settings.dailyCalorieGoal = value
        settings.tdeeLastRecalibratedAt = Date()
        record(.applied, applied: value)
    }

    private func applyEdited(_ value: Double) {
        settings.dailyCalorieGoal = value
        settings.tdeeLastRecalibratedAt = Date()
        record(.edited, applied: value)
    }

    private func skip() {
        record(.skipped, applied: nil)
    }

    private func record(_ status: CheckinStatus, applied: Double?) {
        let snap = suggestion.dataSnapshot
        let checkin = WeeklyCheckin(
            date: Date(),
            status: status,
            oldTarget: suggestion.oldTarget,
            suggestedTarget: suggestion.suggestedTarget,
            appliedTarget: applied,
            reasonCode: status == .skipped ? .userSkipped : (status == .edited ? .userEdited : suggestion.reasonCode),
            trendWeight: snap.trendWeight,
            trendChange14d: snap.trendChange14d,
            avgCaloriesLogged14d: snap.avgCaloriesLogged14d,
            tdeeEstimate: snap.tdeeEstimate,
            weighingsCount7d: snap.weighingsCount7d,
            logDaysCount7d: snap.logDaysCount7d,
            trendStddev7d: snap.trendStddev7d
        )
        modelContext.insert(checkin)
    }
}
```

- [ ] **Step 3: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 4: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCard.swift GabrielFuel/GabrielFuel/Views/Home/EditTargetSheet.swift
git commit -m "feat: add WeeklyCheckinCard with apply/edit/skip + EditTargetSheet"
```

### Task 5.3: Sunday-trigger logic in HomeView

**Context:** Existing HomeView (line 199-352) has @Query for `entries`, `settings` and a `currentSettings` helper (line 210). We add three new @Queries and a `shouldShowCheckinCard` computed, then inject two cards into the existing `VStack(spacing: 12)` at line 283 (after `MealSlotView`s).

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Home/HomeView.swift`

- [ ] **Step 1: Add new @Queries**

In `HomeView`, just below the existing `@Query private var settings: [UserSettings]` (line 202), add:

```swift
    @Query private var allWeighings: [WeightEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var allCheckins: [WeeklyCheckin]
```

- [ ] **Step 2: Add the `shouldShowCheckinCard` computed property**

Just below `private var hasGoal: Bool { ... }` (line 211), add:

```swift
    /// Show the check-in card on the most recent Sunday OR later if no checkin row
    /// exists yet for that Sunday. Hides once the user has acted on it.
    private var shouldShowCheckinCard: Bool {
        guard currentSettings.adaptiveModeEnabled else { return false }
        let calendar = Calendar.current
        let today = Date()
        let weekday = calendar.component(.weekday, from: today)
        // Calendar.weekday: 1=Sun, 2=Mon, ..., 7=Sat → days back to most recent Sunday
        let daysBack = weekday - 1
        guard let mostRecentSunday = calendar.date(byAdding: .day, value: -daysBack, to: today) else {
            return false
        }
        let sundayDay = calendar.startOfDay(for: mostRecentSunday)
        return !allCheckins.contains { $0.date == sundayDay }
    }
```

- [ ] **Step 3: Inject the cards into the layout**

In `HomeView.body`, the inner `VStack(spacing: 12)` block starts at line 283. The block currently ends with the meal-slot `ForEach` closing brace before `.padding(.horizontal, 16)` at line 317. Add the adaptive cards INSIDE that VStack, AFTER the meal-slot `ForEach` (so right before line 316/317). Replace lines 304-315 (the `ForEach(MealType.allCases, ...)` block) plus what follows up to the closing `}` of the VStack (line 316) with:

```swift
                        ForEach(MealType.allCases, id: \.self) { mealType in
                            MealSlotView(
                                mealType: mealType,
                                entries: viewModel.entries(for: mealType, from: dayEntries),
                                useKJ: currentSettings.useKilojoules
                            ) {
                                selectedMealType = mealType
                                showAddFood = true
                            } onDelete: { entry in
                                handleDelete(entry)
                            }
                        }

                        // Phase 2: Adaptive cards (only when adaptive mode is on)
                        if currentSettings.adaptiveModeEnabled {
                            ForecastCard(settings: currentSettings)

                            if shouldShowCheckinCard {
                                let suggestion = AdaptiveAlgorithmService.computeWeeklyCheckin(
                                    weighings: allWeighings,
                                    logs: entries,
                                    currentTarget: currentSettings.dailyCalorieGoal,
                                    goalRateKgPerWeek: currentSettings.weeklyRateKg ?? 0,
                                    mode: currentSettings.goalMode ?? .maintain
                                )
                                WeeklyCheckinCard(settings: currentSettings, suggestion: suggestion)
                            }
                        }
                    }
```

- [ ] **Step 4: Build**

```bash
cd /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Home/HomeView.swift
git commit -m "feat: integrate ForecastCard + WeeklyCheckinCard into HomeView"
```

---

## Wave 6 — Stats UI

### Task 6.1: Replace WeightChartView's linear-regression trend with EWMA when adaptive mode is on

**Context:** The existing `WeightChartView` (lines 217-232) computes a linear-regression trend line. When adaptive mode is on, the EWMA trend is the "official" trend used by the algorithm — showing both lines is confusing. So we conditionally swap.

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/WeightChartView.swift`

- [ ] **Step 1: Replace the `trendLine` computed property**

In `WeightChartView.swift`, replace the entire `trendLine` computed property (currently at lines 217-232: starts with `// Linear regression trend points`) with this conditional version:

```swift
    /// Trend points to overlay on the weight chart. When adaptive mode is on, uses the
    /// algorithm's EWMA-smoothed trend (matches what the check-in math uses). Otherwise
    /// falls back to the simple linear regression that existed before Phase 2.
    private var trendLine: [(date: Date, weight: Double)] {
        let adaptive = settings.first?.adaptiveModeEnabled ?? false
        if adaptive {
            // EWMA trend, restricted to the chart's filtered date range.
            let allTrend = TrendWeightCalculator.computeTrend(weighings: allWeightEntries)
            guard let firstDate = sorted.first?.date,
                  let lastDate = sorted.last?.date else { return [] }
            return allTrend
                .filter { $0.date >= firstDate && $0.date <= lastDate }
                .map { (date: $0.date, weight: $0.trend) }
        } else {
            // Original linear regression.
            guard sorted.count >= 2 else { return [] }
            let xs = sorted.enumerated().map { Double($0.offset) }
            let ys = sorted.map { $0.weight }
            let n = Double(xs.count)
            let sumX = xs.reduce(0, +), sumY = ys.reduce(0, +)
            let sumXY = zip(xs, ys).reduce(0.0) { $0 + $1.0 * $1.1 }
            let sumX2 = xs.reduce(0.0) { $0 + $1 * $1 }
            let denom = n * sumX2 - sumX * sumX
            guard denom != 0 else { return [] }
            let slope = (n * sumXY - sumX * sumY) / denom
            let intercept = (sumY - slope * sumX) / n
            return sorted.enumerated().map { i, e in
                (date: e.date, weight: slope * Double(i) + intercept)
            }
        }
    }
```

The `allWeightEntries` and `settings` queries already exist on the view (lines 11-12); we reuse them — no new state needed. The existing `Chart { ForEach(trendLine, id: \.date) ... }` block (lines 171-180) already renders these points and continues to work unchanged.

- [ ] **Step 2: Build**

```bash
cd /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Stats/WeightChartView.swift
git commit -m "feat: switch WeightChartView trend to EWMA when adaptive mode active"
```

### Task 6.2: AdjustmentHistoryView (last 12 entries)

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Stats/AdjustmentHistoryView.swift`

- [ ] **Step 1: Create the view**

```swift
import SwiftUI
import SwiftData

/// Shows the last 12 weekly check-ins inline. "Show all" navigates to the full history.
struct AdjustmentHistoryView: View {
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]
    @State private var showAll = false

    private var visible: [WeeklyCheckin] {
        Array(checkins.prefix(12))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Anpassungsverlauf").font(.headline)
                Spacer()
                if checkins.count > 12 {
                    Button("Alle anzeigen") { showAll = true }
                        .font(.caption)
                }
            }

            if checkins.isEmpty {
                Text("Noch keine Check-ins.")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
            } else {
                ForEach(visible) { c in
                    AdjustmentRow(checkin: c)
                }
            }
        }
        .sheet(isPresented: $showAll) {
            AllAdjustmentsView()
        }
    }
}

private struct AdjustmentRow: View {
    let checkin: WeeklyCheckin
    private var dateString: String {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yy"
        return f.string(from: checkin.date)
    }

    var body: some View {
        HStack {
            Text(dateString).font(.caption).monospacedDigit()
            Spacer()
            switch checkin.status {
            case .applied, .edited:
                if let applied = checkin.appliedTarget {
                    Text("\(Int(checkin.oldTarget)) → \(Int(applied))")
                        .font(.caption)
                        .monospacedDigit()
                }
            case .skipped:
                Text("Übersprungen").font(.caption).foregroundStyle(.secondary)
            case .ignored:
                Text("Ignoriert").font(.caption).foregroundStyle(.secondary)
            case .insufficientData:
                Text("Daten unzulänglich").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            statusBadge
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch checkin.status {
        case .applied:
            Text("✓").foregroundStyle(.green)
        case .edited:
            Text("✎").foregroundStyle(.orange)
        case .skipped:
            Text("⊘").foregroundStyle(.secondary)
        case .ignored:
            Text("·").foregroundStyle(.tertiary)
        case .insufficientData:
            Text("⚠").foregroundStyle(.yellow)
        }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Stats/AdjustmentHistoryView.swift
git commit -m "feat: add AdjustmentHistoryView (inline 12-entry summary)"
```

### Task 6.3: AllAdjustmentsView (full history)

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/AllAdjustmentsView.swift`

- [ ] **Step 1: Replace the stub with the real implementation**

```swift
import SwiftUI
import SwiftData

/// Full-history view of every WeeklyCheckin ever recorded. Reached via "Show all"
/// from AdjustmentHistoryView and from the "Anpassungsverlauf" link in CalorieGoalDetailSheet.
struct AllAdjustmentsView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    var body: some View {
        NavigationStack {
            List {
                if checkins.isEmpty {
                    Text("Noch keine Check-ins.").foregroundStyle(.secondary)
                } else {
                    ForEach(checkins) { c in
                        DisclosureGroup {
                            DetailRows(checkin: c)
                        } label: {
                            CheckinSummaryRow(checkin: c)
                        }
                    }
                }
            }
            .navigationTitle("Anpassungsverlauf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }
}

private struct CheckinSummaryRow: View {
    let checkin: WeeklyCheckin
    private var dateString: String {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yyyy"
        return f.string(from: checkin.date)
    }

    var body: some View {
        HStack {
            Text(dateString).font(.subheadline).monospacedDigit()
            Spacer()
            statusText
        }
    }

    @ViewBuilder
    private var statusText: some View {
        switch checkin.status {
        case .applied:
            if let applied = checkin.appliedTarget {
                Text("\(Int(checkin.oldTarget)) → \(Int(applied)) ✓")
                    .foregroundStyle(.green)
                    .monospacedDigit()
            }
        case .edited:
            if let applied = checkin.appliedTarget {
                Text("\(Int(checkin.oldTarget)) → \(Int(applied)) ✎")
                    .foregroundStyle(.orange)
                    .monospacedDigit()
            }
        case .skipped: Text("Übersprungen").foregroundStyle(.secondary)
        case .ignored: Text("Ignoriert").foregroundStyle(.secondary)
        case .insufficientData: Text("Unzulänglich").foregroundStyle(.yellow)
        }
    }
}

private struct DetailRows: View {
    let checkin: WeeklyCheckin

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row("Grund", reasonText(checkin.reasonCode))
            if let trend = checkin.trendWeight {
                row("Trend-Gewicht", String(format: "%.2f kg", trend))
            }
            if let change = checkin.trendChange14d {
                row("Trend-Δ 14T", String(format: "%+.2f kg", change))
            }
            if let avg = checkin.avgCaloriesLogged14d {
                row("Ø geloggt 14T", "\(Int(avg)) kcal")
            }
            if let tdee = checkin.tdeeEstimate {
                row("TDEE-Schätzung", "\(Int(tdee)) kcal")
            }
            row("Wiegungen 7T", "\(checkin.weighingsCount7d)")
            row("Log-Tage 7T", "\(checkin.logDaysCount7d)")
        }
        .padding(.leading)
        .font(.caption)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func reasonText(_ code: ReasonCode) -> String {
        switch code {
        case .trendOnTrack: return "Im Plan"
        case .trendLag: return "Trend zu langsam"
        case .trendOverpace: return "Trend zu schnell"
        case .trendOpposed: return "Trend gegenläufig"
        case .plateau: return "Plateau"
        case .insufficientWeighings: return "Zu wenig Wiegungen"
        case .insufficientLogDays: return "Zu wenig Log-Tage"
        case .highVariance: return "Hohe Schwankung"
        case .userSkipped: return "Übersprungen"
        case .userEdited: return "Manuell angepasst"
        }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Stats/AllAdjustmentsView.swift
git commit -m "feat: implement AllAdjustmentsView (full history with disclosure detail)"
```

### Task 6.4: Wire AdjustmentHistoryView into StatsView

**Context:** Existing StatsView (lines 1-63) already has `@Query private var settings: [UserSettings]` (line 8) and `currentSettings` helper (line 12). The body's `VStack(spacing: 16)` (line 24) contains TimeRangePicker + 4 chart views. We insert the adaptive history section between TimeRangePicker and CalorieChartView (i.e. right after line 25, before line 27).

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Stats/StatsView.swift`

- [ ] **Step 1: Insert the adaptive section**

In `StatsView.swift`, find the `TimeRangePickerView(viewModel: viewModel)` line (line 25). Immediately after it (still inside the `VStack(spacing: 16)`), insert:

```swift
                    if currentSettings.adaptiveModeEnabled {
                        AdjustmentHistoryView()
                            .padding()
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
```

The styling matches the existing `WeightChartView` outer container (compare lines 67-69 of `WeightChartView.swift`).

- [ ] **Step 2: Build**

```bash
cd /Users/gabs/Documents/Claude_Code/Calory_tracker/GabrielFuel
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

Expected: `BUILD SUCCEEDED`.

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Stats/StatsView.swift
git commit -m "feat: integrate AdjustmentHistoryView into StatsView (adaptive section)"
```

---

## Wave 7 — Edge Cases & Polish

### Task 7.1: Target-reached card

**Files:**
- Create: `GabrielFuel/GabrielFuel/Views/Home/TargetReachedCard.swift`
- Modify: `GabrielFuel/GabrielFuel/Views/Home/HomeView.swift`

- [ ] **Step 1: Create the card**

```swift
import SwiftUI
import SwiftData

/// Celebratory card on Home when the user's trend weight reaches their target.
struct TargetReachedCard: View {
    @Bindable var settings: UserSettings

    var body: some View {
        VStack(spacing: 12) {
            Text("🎯 Zielgewicht erreicht!")
                .font(.title2.bold())
            Text("Möchtest du in den Maintain-Modus wechseln, um dein Gewicht zu halten?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Auf Maintain umstellen") {
                settings.goalMode = .maintain
                settings.weeklyRateKg = 0
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }
}
```

- [ ] **Step 2: Add detection logic in HomeView**

Add to `HomeView.swift` (next to the existing adaptive cards):

```swift
private var targetReached: Bool {
    guard currentSettings.adaptiveModeEnabled,
          let target = currentSettings.targetWeightKg,
          let mode = currentSettings.goalMode else { return false }
    let trend = TrendWeightCalculator.computeTrend(weighings: allWeighings).last?.trend ?? 0
    switch mode {
    case .cut: return trend <= target
    case .bulk: return trend >= target
    case .maintain: return false
    }
}

// In the body:
if targetReached {
    TargetReachedCard(settings: currentSettings)
        .padding(.horizontal)
}
```

- [ ] **Step 3: Build & commit**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
git add GabrielFuel/GabrielFuel/Views/Home/TargetReachedCard.swift GabrielFuel/GabrielFuel/Views/Home/HomeView.swift
git commit -m "feat: add target-reached celebration card with maintain switch"
```

### Task 7.2: Plateau & TDEE-drift annotations on check-in card

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCard.swift`

- [ ] **Step 1: Inject plateau + drift into the card**

In `WeeklyCheckinCard.swift`, add helper queries and warning rows:

```swift
// At the top of WeeklyCheckinCard:
@Query private var allWeighings: [WeightEntry]
@Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

// Helper computeds:
private var plateauActive: Bool {
    let trendPoints = TrendWeightCalculator.computeTrend(weighings: allWeighings)
    let cutoff28d = Calendar.current.date(byAdding: .day, value: -28, to: Date())!
    let trendNow = trendPoints.last?.trend ?? 0
    let trend28dAgo = trendPoints.last(where: { $0.date <= cutoff28d })?.trend
    let hasFullHistory = trend28dAgo != nil
    let change = (trendNow - (trend28dAgo ?? trendNow))
    return AdaptiveAlgorithmService.isPlateau(
        trendChange28d: change,
        mode: settings.goalMode ?? .maintain,
        hasFullHistory: hasFullHistory
    )
}

private var driftDetected: Bool {
    let prev = checkins.first(where: { $0.tdeeEstimate != nil })?.tdeeEstimate
    return AdaptiveAlgorithmService.tdeeDriftDetected(
        current: suggestion.dataSnapshot.tdeeEstimate ?? 0,
        previous: prev
    )
}
```

In the card body, after the reason text and before the divider, add:

```swift
if plateauActive {
    Label("Plateau seit 4+ Wochen — Re-Feed oder TDEE-Recalibration erwägen.",
          systemImage: "exclamationmark.triangle.fill")
        .font(.caption)
        .foregroundStyle(.orange)
}
if driftDetected {
    Label("TDEE-Schätzung hat sich deutlich verschoben — möglicher Logging-Wechsel. Anpassung konservativ.",
          systemImage: "info.circle.fill")
        .font(.caption)
        .foregroundStyle(.blue)
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

- [ ] **Step 3: Commit**

```bash
git add GabrielFuel/GabrielFuel/Views/Home/WeeklyCheckinCard.swift
git commit -m "feat: annotate check-in card with plateau and TDEE-drift warnings"
```

### Task 7.3: Manual smoke-test pass (no code, validation)

**Files:** none

- [ ] **Step 1: Build for simulator**

```bash
xcodebuild -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' build 2>&1 | tail -5
```

- [ ] **Step 2: Walk the §10 edge cases manually**

Open the app in the iOS simulator. Validate every row of spec §10:

1. Activate adaptive mode (Settings → Kalorienziel → Adaptiv) → onboarding fires (Tier 2 likely on a fresh DB)
2. Log <4 weighings + <5 log-days in the past 7 days → check-in card shows "Daten unzulänglich" with specific reason text
3. Add 5+ weighings + 7 days of logs → ForecastCard appears, eventually check-in card on Sunday
4. Tap "Edit" → enter a non-multiple-of-25 value → save → confirm displayed value is rounded
5. Tap "Skip" → verify card disappears, history shows "Übersprungen"
6. Toggle adaptive mode off → verify static row returns and `dailyCalorieGoal` reverts to `lastStaticGoal`
7. Toggle adaptive on again → verify previous goal preserved or onboarding flow re-enters

- [ ] **Step 3: Run full test suite**

```bash
xcodebuild test -project GabrielFuel.xcodeproj -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 15' -only-testing:GabrielFuelTests 2>&1 | tail -10
```

Expected: all 38 tests pass, no regressions.

- [ ] **Step 4: Commit no-op marker**

```bash
git commit --allow-empty -m "test: manual smoke-test pass — Phase 2 edge cases verified"
```

### Task 7.4: HealthKit permission flag for basalEnergy

**Files:**
- Verify (and if needed, modify): the app's `Info.plist` or capability config in Xcode.

- [ ] **Step 1: Check existing entitlement**

In Xcode, open the project's "Signing & Capabilities" tab for the `GabrielFuel` target → confirm "HealthKit" is listed → confirm `basalEnergyBurned` access is requested by the read types in `HealthKitService.swift` (already added in Task 3.1).

No additional Info.plist key is needed for `basalEnergyBurned` beyond the existing `NSHealthShareUsageDescription`.

- [ ] **Step 2: Verify on physical device or by re-running the simulator with permission reset**

Run from Xcode → device → Settings → Privacy & Security → Health → GabrielFuel → ensure "Active Energy Burned" + "Basal Energy Burned" toggles are visible.

- [ ] **Step 3: Update existing Info.plist description (optional)**

If `NSHealthShareUsageDescription` references only weight/steps, broaden it. Find the key in `Info.plist` and update its value to:
```
GabrielFuel liest Gewicht, Schritte und Energieumsatz aus Apple Health, um deinen Kalorienbedarf zu schätzen.
```

- [ ] **Step 4: Commit**

```bash
git add GabrielFuel/GabrielFuel/Info.plist 2>/dev/null || true
git commit --allow-empty -m "chore: verify basalEnergyBurned permission via existing HealthKit entitlement"
```

---

## Spec Coverage Map

| Spec section | Implementation tasks |
|--------------|----------------------|
| §3 Mode B+ | Tasks 5.2 (apply/edit/skip), 7.2 (plateau/drift annotations) |
| §4 Goal A+ | Tasks 4.1, 4.2 (onboarding sets mode/rate/target), 5.1 (forecast uses both) |
| §5 Onboarding | Tasks 4.1 (Tier 1), 4.2 (Tier 2), 4.3 (tier routing) |
| §6 TDEE Hierarchy | Tasks 1.5 (Tier 1), 1.6 (Tiers 2-4), 4.2 (HealthKit integration) |
| §7.1 EWMA | Task 1.4 |
| §7.2 Confidence Gate | Task 1.7 |
| §7.3 Weekly Adjustment | Task 1.8 |
| §7.4 Plateau Detection | Tasks 1.9, 7.2 |
| §7.5 Forecast | Tasks 1.10, 5.1 |
| §8.1 Home cards | Tasks 5.1, 5.2, 5.3, 7.1 |
| §8.2 Stats section | Tasks 6.1, 6.2, 6.3, 6.4 |
| §8.3 Settings Pattern 1 | Tasks 4.3, 4.4 |
| §9.1 UserSettings | Task 2.2 |
| §9.2 WeeklyCheckin | Task 2.1 |
| §10 Edge Cases | Tasks 7.1 (target reached), 7.2 (plateau/drift), 7.3 (skip), 5.2 (edit/skip mechanics) |
| §11 Service Layer | Tasks 1.5–1.13, 3.1 |
| §12 Testing | Tasks 1.2–1.13 (unit), 7.3 (integration) |
| §15 Definition of Done | Confirmed by Task 7.3 manual pass |

---

## Plan Status

Plan complete and saved to `docs/superpowers/plans/2026-05-04-adaptive-algorithm.md`.

**Total tasks:** 27 (numbered 0.1 → 7.4)
**Estimated tests at completion:** 38 unit tests + 7 manual smoke-test scenarios
**Estimated commits:** ~30 atomic commits
