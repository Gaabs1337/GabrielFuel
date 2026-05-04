# GabrielFuel — iOS Kalorien-Tracker

## Projektbrief für Claude Code

> Dieses Dokument ist die komplette Spezifikation für eine native iOS-App (SwiftUI, iOS 17+).
> Es enthält alles was Claude Code braucht um die App von Grund auf zu bauen.

---

## 1. Projektziel

Eine minimalistische, werbefreie Kalorien-Tracking-App für iOS. Kein Bloat, keine sozialen Features, keine Abo-Upsells. Nur schnelles, friktionsloses Logging von Mahlzeiten mit Kalorien und Makros.

**Zielgerät:** iPhone (kein iPad nötig)
**Min. iOS Version:** 17.0
**Sprache:** Deutsch (UI), Englisch (Code/Kommentare)
**Architektur:** SwiftUI + SwiftData (rein lokal, kein Backend)

---

## 2. Kernfeatures (MVP)

### 2.1 Tagesübersicht (Home Screen)

- Aktueller Tag prominent angezeigt (Datum, Wochentag)
- Kreisdiagramm oder Fortschrittsbalken: Kalorien gegessen vs. Tagesziel
- Makro-Übersicht: Protein / Kohlenhydrate / Fett (in Gramm + prozentual)
- Vier Mahlzeiten-Slots:
  - Frühstück
  - Mittagessen
  - Abendessen
  - Snacks
- Jeder Slot zeigt: Anzahl Einträge, Summe kcal
- Tap auf Slot → öffnet Detail-Ansicht der Mahlzeit
- Wischen nach links/rechts → vorheriger/nächster Tag

### 2.2 Lebensmittel hinzufügen

- "+" Button bei jedem Mahlzeiten-Slot
- **Drei Eingabewege:**
  1. **Suche** — Suchfeld durchsucht zuerst eigene lokale DB, dann OpenFoodFacts API
  2. **Barcode-Scanner** — Kamera öffnet sich, scannt EAN/Barcode, sucht Produkt in OpenFoodFacts
  3. **Quick-Add** — Nur kcal eingeben (für schnelles Logging ohne Produktsuche)
- Neues Lebensmittel manuell anlegen (falls nicht in OpenFoodFacts gefunden):
  - Name (Pflicht)
  - Kalorien pro Portion (Pflicht)
  - Portionsgröße + Einheit (z.B. "100g", "1 Stück", "250ml")
  - Protein in g (optional)
  - Kohlenhydrate in g (optional)
  - Fett in g (optional)
- Menge anpassen (z.B. 0.5 Portionen, 2 Portionen)
- Zuletzt verwendet: Die letzten 10 geloggten Lebensmittel oben in der Liste
- Wenn ein Lebensmittel aus OpenFoodFacts gewählt wird → wird automatisch in die lokale DB kopiert (offline-fähig beim nächsten Mal)

### 2.6 OpenFoodFacts Integration

- **API:** https://world.openfoodfacts.org/api/v2/
- Kein API-Key nötig, komplett frei und open-source
- **Suche:** `GET https://world.openfoodfacts.org/cgi/search.pl?search_terms={query}&search_simple=1&action=process&json=1&page_size=20&countries_tags=de`
  - Parameter `countries_tags=de` bevorzugt Produkte aus DACH-Raum
- **Barcode-Lookup:** `GET https://world.openfoodfacts.org/api/v2/product/{barcode}.json`
- **Relevante Felder aus der API-Response:**
  - `product.product_name` → Name
  - `product.nutriments.energy-kcal_100g` → Kalorien pro 100g
  - `product.nutriments.proteins_100g` → Protein pro 100g
  - `product.nutriments.carbohydrates_100g` → Carbs pro 100g
  - `product.nutriments.fat_100g` → Fett pro 100g
  - `product.serving_size` → Portionsgröße (z.B. "30g")
  - `product.image_front_small_url` → Produktbild (optional anzeigen)
- **Fehlerbehandlung:**
  - Produkt nicht gefunden → "Nicht gefunden. Manuell anlegen?" anbieten
  - Nährwerte unvollständig → fehlende Felder als optional behandeln, Warnung anzeigen
  - Kein Internet → nur lokale DB durchsuchen, Info-Banner "Offline — nur gespeicherte Lebensmittel"
- **Rate Limiting:** Max 10 Requests pro Minute (User-Agent Header setzen: `GabrielFuel iOS App`)

### 2.7 Barcode-Scanner

- Nutzt **AVFoundation** (native iOS Kamera-Framework, kein externes Package)
- Unterstützte Formate: EAN-8, EAN-13, UPC-A, UPC-E (deckt alle Lebensmittelverpackungen ab)
- **UI:** Kamera-Fullscreen mit Scan-Bereich-Overlay (Rechteck in der Mitte)
- **Flow:**
  1. User tippt auf Barcode-Icon im AddFoodSheet
  2. Kamera öffnet sich (Permission-Dialog beim ersten Mal)
  3. Barcode wird erkannt → automatischer API-Call an OpenFoodFacts
  4. Produkt gefunden → Nährwerte anzeigen, User bestätigt und wählt Portion
  5. Produkt nicht gefunden → "Nicht in der Datenbank. Manuell anlegen?" mit Option die Nährwerte von der Packung einzutippen
- **Kamera-Permission:** `NSCameraUsageDescription` in Info.plist: "GabrielFuel benötigt Kamerazugriff um Barcodes auf Lebensmittelverpackungen zu scannen."
- Haptic Feedback wenn Barcode erkannt wird
- Taschenlampen-Toggle für schlechte Lichtverhältnisse

### 2.3 Eigene Lebensmittel-Datenbank

- Alle einmal eingegebenen Lebensmittel werden gespeichert
- Durchsuchbar nach Name
- Editierbar (Nährwerte nachträglich ändern)
- Löschbar (mit Bestätigung)
- Favoriten markierbar (⭐) → erscheinen in der Suche ganz oben

### 2.4 Statistiken / Verlauf

- **Zeitraum frei wählbar:** Segmented Control für Schnellwahl (7T / 30T / 90T) + Custom Date Picker für beliebigen Zeitraum
- **Alle Charts und Durchschnitte passen sich dynamisch an den gewählten Zeitraum an**

#### 2.4.1 Kalorien-Übersicht
- Balkendiagramm: tägliche kcal vs. Ziel-Linie
- Balken rot wenn über Ziel, orange wenn im Bereich, grau wenn kein Eintrag
- Durchschnitt kcal/Tag als Zahl über dem Chart
- Abweichung vom Ziel in % (z.B. "Ø 4% unter Ziel")

#### 2.4.2 Makro-Trends
- Liniendiagramm mit drei Linien: Protein (blau), Carbs (orange), Fett (rot)
- Y-Achse in Gramm, X-Achse = Tage
- Gleitender 7-Tage-Durchschnitt als geglättete Linie
- Ziel-Linien gestrichelt eingeblendet
- Tap auf einen Tag → Detail-Popup mit exakten Werten

#### 2.4.3 Gewichtsverlauf
- Liniendiagramm mit Datenpunkten
- Trend-Linie (linearer oder gleitender Durchschnitt)
- Delta-Anzeige: "−2.3 kg seit [Startdatum des Zeitraums]"
- Gewicht eintragen: "+" Button direkt im Chart-Header → Modal mit NumPad-Input (kg, eine Dezimalstelle)
- Optionaler Notiz-Text pro Eintrag (z.B. "nach dem Urlaub")

#### 2.4.4 Muster & Insights
- Streak-Anzeige: Wie viele Tage in Folge geloggt (🔥)
- Bester Tag (höchste Protein-Compliance oder nächster an kcal-Ziel)
- Schlechtester Tag (größte Abweichung vom Ziel)
- Wochentag-Heatmap: An welchem Wochentag isst du am meisten/wenigsten? (z.B. "Samstags Ø 350 kcal über Ziel")
- Konsistenz-Score: Wie oft warst du innerhalb ±10% deines Ziels?

### 2.5 Apple Health Integration

- **Framework:** HealthKit (nativ, kein externes Package)
- **Berechtigungen (Info.plist):**
  - `NSHealthShareUsageDescription`: "GabrielFuel liest dein Gewicht und deine Aktivitätsdaten aus Apple Health."
  - `NSHealthUpdateUsageDescription`: "GabrielFuel speichert deine Kalorien- und Gewichtsdaten in Apple Health."
- **Lesen (Import):**
  - `HKQuantityType.bodyMass` → Gewicht (falls in anderer App eingetragen, automatisch in GabrielFuel übernehmen)
  - `HKQuantityType.stepCount` → Schritte anzeigen auf Home-Screen (optional)
  - `HKQuantityType.activeEnergyBurned` → Aktivitätskalorien für "Netto-Kalorien" Berechnung
- **Schreiben (Export):**
  - `HKQuantityType.bodyMass` → Gewichtseinträge aus GabrielFuel nach Apple Health schreiben
  - `HKQuantityType.dietaryEnergyConsumed` → Geloggte Kalorien
  - `HKQuantityType.dietaryProtein` → Protein
  - `HKQuantityType.dietaryCarbohydrates` → Carbs
  - `HKQuantityType.dietaryFatTotal` → Fett
- **Sync-Logik:**
  - Beim App-Start: Gewichtsdaten der letzten 7 Tage aus HealthKit lesen, fehlende Einträge importieren
  - Nach jedem Log-Eintrag: Tages-Summen an HealthKit schreiben (debounced, max 1x pro Minute)
  - Duplikat-Vermeidung: Nur GabrielFuel-eigene Einträge überschreiben (via `HKSource` check)
- **UI:**
  - Toggle in Einstellungen: "Apple Health Sync" (an/aus)
  - Beim ersten Aktivieren: HealthKit Permission-Dialog
  - Sync-Status-Indikator (letzter Sync-Zeitpunkt)
- **Graceful Degradation:** App funktioniert komplett ohne HealthKit. Feature ist optional und bricht nichts wenn abgelehnt.

### 2.6 Einstellungen

- Tägliches Kalorienziel setzen (z.B. 2200 kcal)
- Makro-Ziele setzen (z.B. 150g Protein, 250g Carbs, 70g Fett)
- Einheit umschalten: kcal / kJ
- Apple Health Sync (Toggle, siehe 2.5)
- Daten exportieren (CSV)
- Alle Daten löschen (mit doppelter Bestätigung)

---

## 3. Datenmodell (SwiftData)

### FoodItem (Lebensmittel-Datenbank)

```swift
@Model
class FoodItem {
    var id: UUID
    var name: String
    var caloriesPerServing: Double    // kcal
    var servingSize: Double           // z.B. 100
    var servingUnit: String           // z.B. "g", "ml", "Stück"
    var proteinPerServing: Double?    // g
    var carbsPerServing: Double?     // g
    var fatPerServing: Double?       // g
    var isFavorite: Bool
    var barcode: String?             // EAN/UPC falls aus OpenFoodFacts
    var openFoodFactsId: String?     // OpenFoodFacts Produkt-ID
    var imageURL: String?            // Produktbild-URL aus OpenFoodFacts
    var source: FoodSource           // .manual oder .openFoodFacts
    var createdAt: Date
    var updatedAt: Date
}

enum FoodSource: String, Codable {
    case manual = "manual"
    case openFoodFacts = "openfoodfacts"
}
```

### LogEntry (Geloggte Mahlzeit)

```swift
@Model
class LogEntry {
    var id: UUID
    var foodItem: FoodItem?          // Referenz, nil bei Quick-Add
    var foodName: String             // Kopie des Namens (falls FoodItem gelöscht wird)
    var servings: Double             // Anzahl Portionen
    var calories: Double             // Berechnete kcal
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var mealType: MealType           // .breakfast, .lunch, .dinner, .snack
    var date: Date                   // Nur Datum, keine Uhrzeit
    var createdAt: Date
}

enum MealType: String, Codable, CaseIterable {
    case breakfast = "Frühstück"
    case lunch = "Mittagessen"
    case dinner = "Abendessen"
    case snack = "Snacks"
}
```

### WeightEntry (Gewicht)

```swift
@Model
class WeightEntry {
    var id: UUID
    var weight: Double               // kg
    var date: Date
    var note: String?
}
```

### UserSettings (Einstellungen)

```swift
@Model
class UserSettings {
    var id: UUID
    var dailyCalorieGoal: Double     // Default: 2000
    var proteinGoal: Double?         // g
    var carbsGoal: Double?           // g
    var fatGoal: Double?             // g
    var useKilojoules: Bool          // Default: false
}
```

---

## 4. Screen-Architektur

```
TabView
├── Tab 1: Tagesübersicht (HomeView)
│   ├── DaySummaryHeader (Datum, kcal-Ring)
│   ├── MacroBarView (P/C/F Balken)
│   └── MealSlotList
│       ├── MealSlotView (Frühstück)
│       ├── MealSlotView (Mittagessen)
│       ├── MealSlotView (Abendessen)
│       └── MealSlotView (Snacks)
│           └── → AddFoodSheet (Modal)
│               ├── SegmentedControl: [Suche | Barcode | Quick-Add]
│               ├── SearchView
│               │   ├── SearchBar
│               │   ├── Zuletzt verwendet (lokale DB)
│               │   ├── Favoriten (lokale DB)
│               │   ├── Lokale Ergebnisse
│               │   └── OpenFoodFacts Ergebnisse (mit Ladeanzeige)
│               ├── BarcodeScannerView
│               │   ├── Kamera-Preview (AVFoundation)
│               │   ├── Scan-Overlay (Rechteck)
│               │   ├── Taschenlampen-Toggle
│               │   └── → FoodResultView (nach erfolgreichem Scan)
│               ├── QuickAddView
│               └── → NewFoodItemView (manuelles Anlegen)
│
├── Tab 2: Statistiken (StatsView)
│   ├── TimeRangePicker (7T / 30T / 90T / Custom DatePicker)
│   ├── CalorieChartView (Balken + Ziel-Linie + Durchschnitt)
│   ├── MacroTrendView (3 Linien + gleitender Durchschnitt)
│   ├── WeightChartView (Linie + Trend + Delta)
│   │   └── → AddWeightSheet (Modal mit NumPad)
│   └── InsightsView (Streak, Bester/Schlechtester Tag, Wochentag-Heatmap, Konsistenz)
│
├── Tab 3: Lebensmittel (FoodDatabaseView)
│   ├── SearchBar
│   ├── FavoritesList
│   └── AllFoodsList
│       └── → FoodItemDetailView (Edit/Delete)
│
└── Tab 4: Einstellungen (SettingsView)
    ├── GoalSettingsView
    ├── AppleHealthToggle
    ├── UnitToggle
    ├── ExportButton
    └── DeleteAllButton
```

---

## 5. Design-Vorgaben

### Farbpalette

- **Primary:** System Blue (iOS default) oder ein custom Grün (#4CAF50)
- **Background:** System Background (unterstützt automatisch Dark Mode)
- **Akzent Kalorien:** Orange/Rot-Gradient für den kcal-Ring
- **Protein:** Blau (#4A90D9)
- **Kohlenhydrate:** Orange (#F5A623)
- **Fett:** Rot (#D0021B)

### Typografie

- System Font (SF Pro) — kein Custom Font nötig
- Große, lesbare Zahlen für kcal-Anzeige
- Kompakte Darstellung in Listen

### UX-Prinzipien

- **Speed first:** Mahlzeit loggen muss in unter 10 Sekunden möglich sein
- **Swipe-Navigation** zwischen Tagen
- **Haptic Feedback** bei wichtigen Aktionen (Eintrag hinzugefügt, Ziel erreicht)
- **Keine Onboarding-Screens** — direkt in die App
- **Dark Mode** automatisch via System

---

## 6. Technische Hinweise

### Projektstruktur

```
GabrielFuel/
├── GabrielFuelApp.swift            // App Entry Point
├── Models/
│   ├── FoodItem.swift
│   ├── LogEntry.swift
│   ├── WeightEntry.swift
│   └── UserSettings.swift
├── Views/
│   ├── Home/
│   │   ├── HomeView.swift
│   │   ├── DaySummaryHeader.swift
│   │   ├── MacroBarView.swift
│   │   ├── MealSlotView.swift
│   │   └── AddFoodSheet.swift
│   ├── Stats/
│   │   ├── StatsView.swift
│   │   ├── TimeRangePicker.swift      // 7T/30T/90T + Custom DatePicker
│   │   ├── CalorieChartView.swift     // Balken + Ziel-Linie
│   │   ├── MacroTrendView.swift       // 3 Linien + gleitender Durchschnitt
│   │   ├── WeightChartView.swift      // Linie + Trend + Delta
│   │   ├── AddWeightSheet.swift       // NumPad Modal für Gewichtseingabe
│   │   └── InsightsView.swift         // Streak, Muster, Heatmap
│   ├── FoodDatabase/
│   │   ├── FoodDatabaseView.swift
│   │   └── FoodItemDetailView.swift
│   ├── Scanner/
│   │   ├── BarcodeScannerView.swift       // AVFoundation Kamera-View
│   │   └── BarcodeScannerCoordinator.swift // UIViewRepresentable Bridge
│   └── Settings/
│       └── SettingsView.swift
├── ViewModels/
│   ├── HomeViewModel.swift
│   ├── StatsViewModel.swift
│   └── FoodDatabaseViewModel.swift
├── Services/
│   ├── OpenFoodFactsService.swift   // API Client für Suche + Barcode-Lookup
│   ├── HealthKitService.swift       // Apple Health lesen/schreiben
│   └── NetworkMonitor.swift         // Online/Offline-Erkennung (NWPathMonitor)
├── Helpers/
│   ├── DateHelper.swift
│   ├── NutritionCalculator.swift
│   └── CSVExporter.swift
└── Assets.xcassets/
```

### Dependencies

- **Keine externen Dependencies.** Alles mit nativen Apple Frameworks:
  - SwiftUI (UI)
  - SwiftData (Persistenz)
  - Charts (Swift Charts für Statistiken)
  - AVFoundation (Barcode-Scanner / Kamera)
  - HealthKit (Apple Health lesen/schreiben)
  - Network (NWPathMonitor für Online/Offline-Erkennung)

### Wichtige Implementation Details

1. **Datum-Handling:** Alle Dates auf Calendar.startOfDay() normalisieren für Tagesgruppierung
2. **Suche:** Case-insensitive, enthält-Suche auf FoodItem.name — zuerst lokal, dann OpenFoodFacts mit 300ms Debounce
3. **Swipe zwischen Tagen:** TabView mit .tabViewStyle(.page) oder custom Gesture
4. **CSV-Export:** ShareLink mit generiertem CSV-File
5. **Offline-First:** App funktioniert immer — OpenFoodFacts und HealthKit sind Bonus-Features, nicht Voraussetzungen
6. **Haptics:** UIImpactFeedbackGenerator für Feedback
7. **Barcode-Scanner:** UIViewRepresentable wrapper um AVCaptureSession, kein UIKit-ViewController nötig
8. **API-Calls:** async/await mit URLSession, kein Alamofire oder andere Libs
9. **HealthKit:** Entitlement im Xcode-Projekt aktivieren (Signing & Capabilities → HealthKit). Permission wird nur beim ersten Toggle in Settings angefragt.
10. **Charts:** Swift Charts mit `LineMark`, `BarMark`, `RuleMark` (für Ziel-Linien). Gleitender Durchschnitt als berechnete Serie.

---

## 7. Nicht im Scope (bewusst ausgelassen)

- ❌ Cloud-Sync / Supabase
- ❌ Rezepte / Meal Planning
- ❌ Soziale Features
- ❌ iPad-Support
- ❌ Apple Watch
- ❌ Widgets
- ❌ Notifications / Erinnerungen
- ❌ Mehrsprachigkeit (nur Deutsch)
- ❌ Onboarding Flow
- ❌ AI Food Scanner (Foto → Erkennung)
- ❌ Intermittent Fasting Tracker

---

## 8. Anweisungen an Claude Code

### Generelle Regeln

- Schreib sauberen, idiomatischen Swift-Code
- Verwende SwiftUI best practices (kein UIKit wenn nicht nötig)
- Kommentare auf Englisch
- UI-Texte auf Deutsch
- Nutze @Observable (iOS 17) statt ObservableObject wo möglich
- Verwende Swift Charts für alle Diagramme
- Kein Storyboard, kein XIB — alles SwiftUI
- Error handling: Graceful degradation, keine Crashes

### Build-Reihenfolge

1. **Phase 1:** Xcode-Projekt + SwiftData Models + App Shell mit TabView
2. **Phase 2:** HomeView mit Tagesübersicht und kcal-Ring
3. **Phase 3:** AddFoodSheet + manuelles Lebensmittel anlegen + lokale Suche
4. **Phase 4:** Logging-Flow (Mahlzeit → Slot → Eintrag)
5. **Phase 5:** OpenFoodFacts API Integration (Suche + Barcode-Lookup Service)
6. **Phase 6:** Barcode-Scanner (AVFoundation Kamera-View)
7. **Phase 7:** Lebensmittel-Datenbank (CRUD, Favoriten, Edit/Delete)
8. **Phase 8:** Statistiken — Kalorien-Chart + Makro-Trends + TimeRangePicker
9. **Phase 9:** Gewichtsverlauf — WeightChartView + AddWeightSheet + Trend-Linie
10. **Phase 10:** Insights — Streak, Muster, Wochentag-Heatmap, Konsistenz-Score
11. **Phase 11:** Apple Health Integration (HealthKitService + Settings-Toggle)
12. **Phase 12:** Einstellungen + CSV-Export
13. **Phase 13:** Polish (Haptics, Animationen, Offline-Banner, Edge Cases)

### Prompt-Template für Claude Code

Wenn du Claude Code anweist, verwende dieses Format:

```
Lies das Projektbrief in kalorientracker-brief.md.

Wir bauen Phase [X]. Erstelle folgende Dateien:
- [Dateiliste]

Anforderungen:
- [Spezifische Anforderungen aus dem Brief]

Kontext:
- [Was bereits gebaut wurde]
```

---

## 9. Spätere Erweiterungen (v2+)

Für die Zukunft vorgemerkt, aber NICHT jetzt bauen:

- AI Food Scanner (Foto vom Teller → Zutaten + Kalorien schätzen via Vision API)
- iCloud Sync (CloudKit oder Supabase)
- Widgets (WidgetKit — Tages-kcal auf dem Homescreen)
- Rezepte (mehrere FoodItems zusammenfassen zu einer Mahlzeit)
- Import aus Yazio (CSV/JSON)
- Shortcuts-Integration (Siri — "Log 2 Eier zum Frühstück")
- Intermittent Fasting Tracker
- Wasser-Tracker
- Meal Planning (Mahlzeiten im Voraus planen)
- Apple Watch Companion App
