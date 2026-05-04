# GabrielFuel — Next Steps

## Status
- All 33 Swift files written and documented
- 3 bugs fixed (force-unwrap crash, weekday label nil-safety, wrong Optional.map usage)
- `** BUILD SUCCEEDED **` on iOS Simulator 26.4

---

## Required Before First Run

### 1. Xcode Signing
Open `GabrielFuel/GabrielFuel.xcodeproj` → select the `GabrielFuel` target → **Signing & Capabilities** → set your Apple Developer Team.

### 2. HealthKit Entitlement
In **Signing & Capabilities** → click **+** → add **HealthKit**. Without this, `HealthKitService` compiles but silently does nothing at runtime.

### 3. App Icon
`Assets.xcassets/AppIcon.appiconset` has no image. Add a 1024×1024 PNG. Any placeholder works for testing.

---

## Testing Checklist (Manual)

### Home Screen
- [ ] Calorie ring animates correctly when entries are added
- [ ] Ring turns red when over goal
- [ ] Swipe left/right navigates days; forward swipe disabled on today
- [ ] Each meal slot shows correct kcal sum
- [ ] Delete entry via swipe → calories update immediately

### Add Food — Search Tab
- [ ] Typing shows local results immediately
- [ ] After 300ms delay, OpenFoodFacts results appear below local results
- [ ] Offline banner appears when airplane mode is on; OFF search suppressed
- [ ] Selecting an OFF product creates a local `FoodItem` (visible in Lebensmittel tab)
- [ ] "Neu anlegen" pre-fills the name field with the current search text

### Add Food — Barcode Tab
- [ ] Camera permission dialog appears on first use
- [ ] Torch toggle works in low light
- [ ] Valid EAN-13 barcode → product found → portion picker opens
- [ ] Unknown barcode → "Nicht gefunden" message shown
- [ ] Haptic feedback fires on scan

### Add Food — Quick-Add Tab
- [ ] Entering kcal and tapping "Hinzufügen" creates an entry with no `foodItem` reference
- [ ] Empty/zero input keeps the button disabled

### Lebensmittel Tab
- [ ] Search filters by name (case-insensitive)
- [ ] Star toggle persists across app restarts
- [ ] Edit sheet saves changes to all fields
- [ ] Delete with confirmation removes the item

### Statistiken Tab
- [ ] Time range picker updates all charts immediately
- [ ] Custom date picker appears only when "Eigener" is selected
- [ ] Calorie bars are grey for empty days, orange/red for logged days
- [ ] Macro trend lines show 7-day moving average (smoothed vs raw)
- [ ] Weight chart delta label shows correct sign (−2.3 kg or +1.2 kg)
- [ ] Adding a weight entry via "+" appears in the chart immediately
- [ ] Streak counter increments correctly; resets to 0 if today has no entries

### Einstellungen Tab
- [ ] Changing calorie goal immediately updates the ring on Home
- [ ] kJ toggle switches all displays throughout the app
- [ ] CSV export opens share sheet with correct content
- [ ] "Alle Daten löschen" requires two confirmations before deleting

### Apple Health (requires physical device)
- [ ] Toggling sync on triggers the permission dialog
- [ ] After permission granted, weight entries write to Health app
- [ ] Toggling sync off stops further writes (no automatic cleanup of past writes)

---

## Known Limitations

| Area | Issue | Fix |
|------|-------|-----|
| Barcode scanner | `AVCaptureVideoPreviewLayer` frame is set once at `makeUIView` — rotation may clip the preview | Override `layoutSubviews` in `ScannerRepresentable.makeUIView` to update `layer.frame` |
| HealthKit sync | Writes calories/macros but does not debounce per-entry writes — multiple rapid logs trigger multiple HK writes | Add a `DispatchWorkItem` debounce (1 min) in `AddFoodSheet` before calling `writeCalories` |
| HealthKit dedup | Imported weight entries from other apps are indistinguishable from GabrielFuel entries at the model level | Tag saves with a `HKMetadataKeyExternalUUID` keyed to the `WeightEntry.id` and filter on read |
| Off-by-one | `weekdayAverages` uses weekday=1…7 (Sun…Sat, US convention). German users expect Mon first | Remap output array to start from weekday=2 (Mon) and wrap Sun to the end |
| No HealthKit write trigger | `HealthKitService.writeCalories` is implemented but never called after a log entry is saved | Call it from `PortionPickerView` / `OFFPortionPickerView` / `QuickAddView` after `modelContext.insert` |

---

## Recommended Polish (v1.1)

- **Animations:** Add `.transition(.scale)` when a `LogEntry` row is inserted into a `MealSlotView`
- **Empty states:** Show a friendly illustration on the Home screen when no entries exist for the day
- **Offline indicator:** The offline banner in `SearchFoodView` only appears inside the search sheet — add a persistent status bar indicator on `HomeView`
- **Serving size parser:** `createFoodItem(from:context:)` uses a naive digit-filter for parsing "30g" — replace with a regex to handle "1 biscuit (30g)" patterns
- **iPad guard:** `Info.plist` restricts to iPhone via `UISupportedInterfaceOrientations_iPhone` but adding `UISupportedInterfaceOrientations_iPad` as empty would prevent accidental iPad launch

## v2 Features (from brief)

- iCloud sync via CloudKit
- WidgetKit — today's kcal on the Lock Screen
- Siri Shortcuts — "Log 2 eggs to breakfast"
- Recipes — group multiple `FoodItem`s into a single loggable meal
- AI food scanner — Vision API photo → ingredient recognition
- Water tracker
- Apple Watch companion
