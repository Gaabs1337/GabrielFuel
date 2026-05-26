# GEWICHT-Karte Premium-Redesign — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redesign the inline GEWICHT card on Home into a premium showpiece — hero number + trend pill + 30-day Swift Charts sparkline + connected "glow" stepper (Variant 2) + optional goal-progress bar — while keeping all existing behavior (optimistic update, 0.5s debounce, HealthKit sync, tap → AddWeightSheet).

**Architecture:** Extract the testable presentation math (goal progress + sparkline windowing) into a new pure `WeightCardMetrics` helper in `Helpers/`, unit-tested with XCTest. The SwiftUI view consumes those helpers; visual pieces (glow stepper, Charts sparkline, goal bar) are verified by build + simulator inspection. A small adaptive `seaGlassGlow` color token is added to AppTheme.

**Tech Stack:** SwiftUI, SwiftData (`@Query`), Swift Charts, XCTest. Xcode project `GabrielFuel/GabrielFuel.xcodeproj`, scheme `GabrielFuel`, test target `GabrielFuelTests`. The pbxproj references files explicitly (not auto-synced) using an `AAA<NNN>` / `BBB<NNN>` UUID convention — new files must be wired in manually.

**Test/build commands:**
- Tests (subset): `cd GabrielFuel && xcodebuild test -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:GabrielFuelTests/WeightCardMetricsTests 2>&1 | tail -30`
- Full build: `cd GabrielFuel && xcodebuild build -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -30`

---

### Task 0: Baseline

- [ ] **Step 1: Confirm clean build + green tests before any change**

Run: `cd GabrielFuel && xcodebuild build -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

Run: `cd GabrielFuel && xcodebuild test -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:GabrielFuelTests/TrendWeightCalculatorTests 2>&1 | tail -5`
Expected: `** TEST SUCCEEDED **`

If baseline is red, STOP and report — do not build on a broken tree.

---

### Task 1: `WeightCardMetrics` pure helper (TDD)

**Files:**
- Create: `GabrielFuel/GabrielFuel/Helpers/WeightCardMetrics.swift`
- Create test: `GabrielFuelTests/WeightCardMetricsTests.swift`
- Modify (wire both into targets): `GabrielFuel/GabrielFuel.xcodeproj/project.pbxproj`

- [ ] **Step 1: Write the test file**

`GabrielFuelTests/WeightCardMetricsTests.swift`:

```swift
import XCTest
@testable import GabrielFuel

final class WeightCardMetricsTests: XCTestCase {

    // MARK: Goal progress

    func test_goalProgress_cut_halfway() {
        let p = WeightCardMetrics.goalProgress(startKg: 88, currentKg: 84, targetKg: 80)
        XCTAssertEqual(p?.fraction ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(p?.remainingKg ?? 0, -4, accuracy: 0.0001)
    }

    func test_goalProgress_bulk_quarter() {
        let p = WeightCardMetrics.goalProgress(startKg: 70, currentKg: 72, targetKg: 78)
        XCTAssertEqual(p?.fraction ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(p?.remainingKg ?? 0, 6, accuracy: 0.0001)
    }

    func test_goalProgress_clamps_when_overshot() {
        let p = WeightCardMetrics.goalProgress(startKg: 88, currentKg: 79, targetKg: 80)
        XCTAssertEqual(p?.fraction ?? -1, 1.0, accuracy: 0.0001)
    }

    func test_goalProgress_clamps_when_moved_wrong_way() {
        let p = WeightCardMetrics.goalProgress(startKg: 88, currentKg: 90, targetKg: 80)
        XCTAssertEqual(p?.fraction ?? -1, 0.0, accuracy: 0.0001)
    }

    func test_goalProgress_nil_when_span_tiny() {
        XCTAssertNil(WeightCardMetrics.goalProgress(startKg: 80.0, currentKg: 80.0, targetKg: 80.05))
    }

    // MARK: Sparkline

    private static func day(_ daysAgo: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
    }

    func test_sparkline_filters_to_window() {
        let entries = [
            WeightEntry(weight: 90, date: Self.day(40)),
            WeightEntry(weight: 85, date: Self.day(20)),
            WeightEntry(weight: 84, date: Self.day(2)),
        ]
        let data = WeightCardMetrics.sparkline(entries: entries, days: 30)
        XCTAssertEqual(data.rawPoints.count, 2)
        XCTAssertEqual(data.rawPoints.first?.value, 85)
        XCTAssertEqual(data.rawPoints.last?.value, 84)
    }

    func test_sparkline_not_visible_with_one_point() {
        let data = WeightCardMetrics.sparkline(entries: [WeightEntry(weight: 84, date: Self.day(1))], days: 30)
        XCTAssertFalse(data.isVisible)
    }

    func test_sparkline_visible_with_two_points_no_trend() {
        let data = WeightCardMetrics.sparkline(entries: [
            WeightEntry(weight: 85, date: Self.day(10)),
            WeightEntry(weight: 84, date: Self.day(1)),
        ], days: 30)
        XCTAssertTrue(data.isVisible)
        XCTAssertTrue(data.trendPoints.isEmpty)
    }

    func test_sparkline_has_trend_with_five_plus() {
        let entries = (0..<6).map { i in WeightEntry(weight: 85 - Double(i) * 0.2, date: Self.day(12 - i)) }
        let data = WeightCardMetrics.sparkline(entries: entries, days: 30)
        XCTAssertFalse(data.trendPoints.isEmpty)
    }
}
```

- [ ] **Step 2: Create the helper implementation**

`GabrielFuel/GabrielFuel/Helpers/WeightCardMetrics.swift`:

```swift
import Foundation

/// Pure presentation-logic helpers for the Home GEWICHT card.
/// Kept separate from the SwiftUI view so the goal-progress and sparkline
/// windowing math can be unit-tested without a view context.
enum WeightCardMetrics {

    // MARK: Goal progress

    struct GoalProgress: Equatable {
        /// 0...1 fraction of the way from the starting weight to the target.
        let fraction: Double
        /// Signed remaining distance to target (target − current). Negative = above target.
        let remainingKg: Double
    }

    /// Progress from `startKg` toward `targetKg`. Direction-agnostic: works for
    /// cuts (target < start) and bulks (target > start). Returns nil when the
    /// start/target span is too small to show meaningful progress.
    static func goalProgress(startKg: Double, currentKg: Double, targetKg: Double) -> GoalProgress? {
        let span = targetKg - startKg
        guard abs(span) >= 0.1 else { return nil }
        let raw = (currentKg - startKg) / span
        let clamped = min(max(raw, 0.0), 1.0)
        return GoalProgress(fraction: clamped, remainingKg: targetKg - currentKg)
    }

    // MARK: Sparkline

    struct DatedValue: Equatable {
        let date: Date
        let value: Double
    }

    struct SparklineData: Equatable {
        /// Actual weigh-ins within the window, chronological.
        let rawPoints: [DatedValue]
        /// EWMA trend within the window (empty when <5 lifetime weighings).
        let trendPoints: [DatedValue]
        /// Whether there is enough data to render a meaningful sparkline.
        var isVisible: Bool { rawPoints.count >= 2 }
    }

    /// Builds sparkline data for the last `days` days relative to `now`.
    /// Trend reuses the Stats EWMA (`TrendWeightCalculator`), filtered to the window.
    static func sparkline(entries: [WeightEntry], now: Date = Date(), days: Int = 30) -> SparklineData {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: now)) ?? now
        let sorted = entries.sorted { $0.date < $1.date }
        let raw = sorted
            .filter { $0.date >= cutoff }
            .map { DatedValue(date: $0.date, value: $0.weight) }
        let trend = TrendWeightCalculator.computeTrend(weighings: entries)
            .filter { $0.date >= cutoff }
            .map { DatedValue(date: $0.date, value: $0.trend) }
        return SparklineData(rawPoints: raw, trendPoints: trend)
    }
}
```

- [ ] **Step 3: Wire both files into the pbxproj**

Use UUIDs `AAA201`/`BBB201` (source, main target) and `AAA200`/`BBB200` (test). Make 8 edits in `GabrielFuel/GabrielFuel.xcodeproj/project.pbxproj`. Read each anchor line first (tabs matter), then insert the new line directly after it.

Source file (`WeightCardMetrics.swift`, main target) — anchors are the four `TrendWeightCalculator.swift` lines:
- After `AAA005AAAAAAAAAAAAAAAAAA /* TrendWeightCalculator.swift in Sources */ = {isa = PBXBuildFile; fileRef = BBB005BBBBBBBBBBBBBBBBBB /* TrendWeightCalculator.swift */; };` add:
  `		AAA201AAAAAAAAAAAAAAAAAA /* WeightCardMetrics.swift in Sources */ = {isa = PBXBuildFile; fileRef = BBB201BBBBBBBBBBBBBBBBBB /* WeightCardMetrics.swift */; };`
- After `BBB005BBBBBBBBBBBBBBBBBB /* TrendWeightCalculator.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = TrendWeightCalculator.swift; sourceTree = "<group>"; };` add:
  `		BBB201BBBBBBBBBBBBBBBBBB /* WeightCardMetrics.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = WeightCardMetrics.swift; sourceTree = "<group>"; };`
- After the Helpers-group child `				BBB005BBBBBBBBBBBBBBBBBB /* TrendWeightCalculator.swift */,` add:
  `				BBB201BBBBBBBBBBBBBBBBBB /* WeightCardMetrics.swift */,`
- After the main-target Sources child `				AAA005AAAAAAAAAAAAAAAAAA /* TrendWeightCalculator.swift in Sources */,` add:
  `				AAA201AAAAAAAAAAAAAAAAAA /* WeightCardMetrics.swift in Sources */,`

Test file (`WeightCardMetricsTests.swift`, test target) — anchors are the four `ServingMathTests.swift` lines:
- After `AAA073AAAAAAAAAAAAAAAAAA /* ServingMathTests.swift in Sources */ = {isa = PBXBuildFile; fileRef = BBB073BBBBBBBBBBBBBBBBBB /* ServingMathTests.swift */; };` add:
  `		AAA200AAAAAAAAAAAAAAAAAA /* WeightCardMetricsTests.swift in Sources */ = {isa = PBXBuildFile; fileRef = BBB200BBBBBBBBBBBBBBBBBB /* WeightCardMetricsTests.swift */; };`
- After `BBB073BBBBBBBBBBBBBBBBBB /* ServingMathTests.swift */ = {isa = PBXFileReference; includeInIndex = 1; lastKnownFileType = sourcecode.swift; path = ServingMathTests.swift; sourceTree = "<group>"; };` add:
  `		BBB200BBBBBBBBBBBBBBBBBB /* WeightCardMetricsTests.swift */ = {isa = PBXFileReference; includeInIndex = 1; lastKnownFileType = sourcecode.swift; path = WeightCardMetricsTests.swift; sourceTree = "<group>"; };`
- After the test-group child `				BBB073BBBBBBBBBBBBBBBBBB /* ServingMathTests.swift */,` add:
  `				BBB200BBBBBBBBBBBBBBBBBB /* WeightCardMetricsTests.swift */,`
- After the test-target Sources child `				AAA073AAAAAAAAAAAAAAAAAA /* ServingMathTests.swift in Sources */,` add:
  `				AAA200AAAAAAAAAAAAAAAAAA /* WeightCardMetricsTests.swift in Sources */,`

- [ ] **Step 4: Run the new tests — expect green**

Run: `cd GabrielFuel && xcodebuild test -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:GabrielFuelTests/WeightCardMetricsTests 2>&1 | tail -30`
Expected: `** TEST SUCCEEDED **`, all 9 tests pass. If a file "cannot find WeightCardMetrics in scope" → a pbxproj wiring step is wrong; re-check Step 3.

- [ ] **Step 5: Commit**

```bash
git add GabrielFuel/GabrielFuel/Helpers/WeightCardMetrics.swift GabrielFuelTests/WeightCardMetricsTests.swift GabrielFuel/GabrielFuel.xcodeproj/project.pbxproj
git commit -m "feat(weight): WeightCardMetrics helper (goal progress + sparkline windowing)"
```

---

### Task 2: `seaGlassGlow` color token

**Files:**
- Modify: `GabrielFuel/GabrielFuel/DesignSystem/AppTheme.swift`

- [ ] **Step 1: Add the token** after the `seaGlassDim` line in the Design Tokens extension:

```swift
    /// Brighter SeaGlass for "glowing" controls (e.g. the Home weight stepper).
    /// Falls back to the standard tint in light mode so it doesn't blow out.
    static let seaGlassGlow  = Color(UIColor.adaptive(light: "0E9F8A", dark: "5FE0C6"))
```

- [ ] **Step 2: Build to confirm it compiles**

Run: `cd GabrielFuel && xcodebuild build -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

(Commit together with Task 3 — the token has no standalone consumer yet.)

---

### Task 3: Redesign `WeightTrackingCard`

**Files:**
- Modify: `GabrielFuel/GabrielFuel/Views/Home/WeightTrackingCard.swift`

This is a visual change — verified by build + simulator, not unit tests.

- [ ] **Step 1: Add `import Charts`** at the top (after `import SwiftData`):

```swift
import SwiftUI
import SwiftData
import Charts
```

- [ ] **Step 2: Add the three computed properties** after the existing `lastWeighedText` computed property:

```swift
    /// Earliest lifetime weigh-in — the reference point for goal progress.
    /// `weightEntries` is reverse-sorted by date, so `.last` is the oldest.
    private var startWeightKg: Double? { weightEntries.last?.weight }

    private var goalProgress: WeightCardMetrics.GoalProgress? {
        guard let target = settings.targetWeightKg,
              let start = startWeightKg,
              let current = displayedWeight else { return nil }
        return WeightCardMetrics.goalProgress(startKg: start, currentKg: current, targetKg: target)
    }

    private var sparklineData: WeightCardMetrics.SparklineData {
        WeightCardMetrics.sparkline(entries: weightEntries)
    }
```

- [ ] **Step 3: Replace the `body` populated branch.** Replace the current top header `HStack { Text("GEWICHT")… Spacer() }` plus the `if let weight = displayedWeight { … }` populated block (everything up to the `} else {` empty-state branch) with:

```swift
            HStack {
                Text("GEWICHT")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Spacer()
                if displayedWeight != nil {
                    Text(lastWeighedText)
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }

            if let weight = displayedWeight {
                HStack(alignment: .center, spacing: 12) {
                    Button {
                        showAddWeightSheet = true
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(String(format: "%.1f", weight))
                                .font(.system(size: 40, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color.textPrimary)
                                .contentTransition(.numericText())
                            Text("kg")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Aktuelles Gewicht: \(String(format: "%.1f", weight)) kg. Tippen für freie Eingabe.")

                    if let trend = trend7dKg {
                        trendPill(trend)
                    }

                    Spacer()

                    glowStepper
                }

                if sparklineData.isVisible {
                    sparkline(sparklineData)
                }

                if let gp = goalProgress, let target = settings.targetWeightKg {
                    goalBar(gp, target: target)
                }
            } else {
```

(The `else` branch with the "Erstes Gewicht eintragen" CTA stays exactly as-is.)

- [ ] **Step 4: Replace the old `stepperButton(...)` function** with the glow stepper + helpers. Delete the entire existing `private func stepperButton(systemImage:label:action:)` and insert:

```swift
    private var glowStepper: some View {
        HStack(spacing: 0) {
            stepperGlyph(systemImage: "minus", label: "Gewicht verringern") {
                adjust(by: -0.1)
            }
            Rectangle()
                .fill(Color.seaGlass.opacity(0.4))
                .frame(width: 0.75, height: 26)
            stepperGlyph(systemImage: "plus", label: "Gewicht erhöhen") {
                adjust(by: 0.1)
            }
        }
        .background(
            LinearGradient(
                colors: [Color.seaGlass.opacity(0.26), Color.seaGlass.opacity(0.14)],
                startPoint: .top, endPoint: .bottom
            )
        )
        .overlay(Capsule().strokeBorder(Color.seaGlass.opacity(0.45), lineWidth: 0.75))
        .clipShape(Capsule())
        .shadow(color: Color.seaGlass.opacity(0.30), radius: 9, y: 2)
    }

    private func stepperGlyph(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Color.seaGlassGlow)
                .frame(width: 52, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func sparkline(_ data: WeightCardMetrics.SparklineData) -> some View {
        let line = data.trendPoints.isEmpty ? data.rawPoints : data.trendPoints
        return ZStack(alignment: .topTrailing) {
            Chart {
                ForEach(line, id: \.date) { p in
                    AreaMark(x: .value("Tag", p.date), y: .value("kg", p.value))
                        .foregroundStyle(
                            LinearGradient(colors: [Color.seaGlass.opacity(0.28), .clear],
                                           startPoint: .top, endPoint: .bottom)
                        )
                        .interpolationMethod(.catmullRom)
                }
                ForEach(line, id: \.date) { p in
                    LineMark(x: .value("Tag", p.date), y: .value("kg", p.value))
                        .foregroundStyle(Color.seaGlass)
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                ForEach(data.rawPoints, id: \.date) { p in
                    PointMark(x: .value("Tag", p.date), y: .value("kg", p.value))
                        .foregroundStyle(Color.textPrimary.opacity(0.35))
                        .symbolSize(16)
                }
                if let last = data.rawPoints.last {
                    PointMark(x: .value("Tag", last.date), y: .value("kg", last.value))
                        .foregroundStyle(Color.seaGlass)
                        .symbolSize(42)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .frame(height: 56)

            Text("30 TAGE")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.textTertiary)
        }
    }

    private func goalBar(_ progress: WeightCardMetrics.GoalProgress, target: Double) -> some View {
        HStack(spacing: 10) {
            Text(String(format: "Ziel %.1f kg", target))
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .fixedSize()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.themeBorder)
                    Capsule().fill(Color.seaGlass)
                        .frame(width: max(0, geo.size.width * progress.fraction))
                }
            }
            .frame(height: 6)
            Text(String(format: "noch %+.1f kg", progress.remainingKg))
                .font(.appCaption)
                .foregroundStyle(Color.seaGlass)
                .fixedSize()
        }
    }
```

- [ ] **Step 5: Build**

Run: `cd GabrielFuel && xcodebuild build -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' 2>&1 | tail -30`
Expected: `** BUILD SUCCEEDED **`. Fix any compile errors before proceeding.

- [ ] **Step 6: Commit**

```bash
git add GabrielFuel/GabrielFuel/DesignSystem/AppTheme.swift GabrielFuel/GabrielFuel/Views/Home/WeightTrackingCard.swift
git commit -m "feat(weight): premium GEWICHT card — hero number, sparkline, glow stepper, goal bar"
```

---

### Task 4: Visual verification in the simulator

- [ ] **Step 1: Boot simulator, install & launch app**

```bash
cd GabrielFuel
xcrun simctl boot "iPhone 17" 2>/dev/null || true
open -a Simulator
xcodebuild build -scheme GabrielFuel -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build 2>&1 | tail -3
xcrun simctl install booted "$(find build/Build/Products -name 'GabrielFuel.app' -maxdepth 2 | head -1)"
xcrun simctl launch booted gabriel.GabrielFuel 2>/dev/null || xcrun simctl launch booted "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$(find build/Build/Products -name 'GabrielFuel.app' -maxdepth 2 | head -1)/Info.plist")"
```

(If the bundle id is unknown, read it from the built app's Info.plist as shown.)

- [ ] **Step 2: Screenshot & inspect Home**

```bash
xcrun simctl io booted screenshot /tmp/weight-card.png
```
Then Read `/tmp/weight-card.png`. Verify: hero number large; trend pill present; glow stepper reads as one connected pill with a soft glow; sparkline renders (if seeded data has ≥2 points in 30 days); goal bar present iff a target is set.

- [ ] **Step 3: Verify states** — using the in-app flows / DummyDataSeeder where available, sanity-check: no weight (CTA), 1 weigh-in (no sparkline), ≥5 weigh-ins (trend line visible), and no target set (goal bar hidden). Note any state that can't be exercised and report it rather than claiming success.

- [ ] **Step 4: Tap − / +** and confirm the hero number animates and persists; tap the number → AddWeightSheet opens. Re-screenshot if helpful.

---

## Self-Review

- **Spec coverage:** header+lastWeighed (Task 3 Step 3 ✓), hero number (✓), trend pill reused (✓), glow stepper Variant 2 (Task 3 Step 4 ✓), 30-day sparkline w/ EWMA + raw dots + area + emphasized latest (✓), goal bar optional + direction-agnostic + clamp + hide rules (Task 1 + Task 3 ✓), states 0/1/2-4/≥5 + no-target (Task 3 conditionals + Task 4 ✓), unchanged behavior: adjust/persist/debounce/HealthKit/AddWeightSheet (untouched ✓), tokens/accessibility (✓). German period decimals kept (✓).
- **Placeholders:** none — all code blocks complete.
- **Type consistency:** `WeightCardMetrics.goalProgress(startKg:currentKg:targetKg:) -> GoalProgress?` with `.fraction`/`.remainingKg`; `WeightCardMetrics.sparkline(entries:now:days:) -> SparklineData` with `.rawPoints`/`.trendPoints`/`.isVisible` of `DatedValue(date:value:)` — used identically in view and tests. `Color.seaGlassGlow` defined in Task 2, consumed in Task 3.

## Out of Scope
- `AddWeightSheet` (input modal) — unchanged.
- OpenFoodFacts robustness (retry/timeout) — separate change.
- Localized decimal separators.
