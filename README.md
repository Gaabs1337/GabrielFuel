# GabrielFuel

Eine minimalistische, werbefreie Kalorien-Tracking-App für iOS. Kein Bloat, keine sozialen Features, keine Abo-Upsells — nur schnelles, friktionsloses Logging mit einem adaptiven Algorithmus, der wöchentlich deine Targets anpasst.

> **Status:** Phase 1 (MVP) + Phase 2 (Adaptiver Algorithmus) + V1 Feature-Erweiterungen (Edit, Onboarding, Workouts, Wasser, Notifications, Rezepte) implementiert. Build 13 ist in Vorbereitung: Debug- und Release-Build, 256 Unit-Tests (1 übersprungen), 15 UI-Tests, 19 Python-Tests, Katalog-Audit und ein unsigniertes Archiv sind geprüft. Geräte- und Upgrade-Durchlauf sowie die Validierung eines signierten Archivs stehen noch aus. Lokal ist derzeit nur eine Apple-Development-Identität verfügbar; für den TestFlight-Export wird eine Apple-Distribution-Identität benötigt.

---

## Was die App kann

### Tagesübersicht (Home)
- Kreisdiagramm: Kalorien gegessen vs. Tagesziel
- Makro-Übersicht (Protein / Carbs / Fett)
- Vier Mahlzeiten-Slots (Frühstück / Mittag / Abend / Snacks)
- Wischen nach links/rechts navigiert zwischen Tagen

### Lebensmittel hinzufügen — fünf Wege
1. **Suche** — durchsucht zuerst lokale DB, dann OpenFoodFacts API (DACH-Raum bevorzugt)
2. **Verlauf** — mahlzeitspezifisch, global oder nur Favoriten
3. **Barcode-Scanner** — AVFoundation-basiert, EAN-8/13/UPC-A/E
4. **Quick-Add** — Kalorien und optional Makros friktionslos loggen
5. **Gespeicherte Mahlzeit** — Meal-Template mit einem Tap loggen

Mehrere Lebensmittel können gesammelt und anschließend mit einem gemeinsamen
„N Lebensmittel hinzufügen“-Button übernommen werden. Typische Mengen werden
pro Lebensmittel und Mahlzeit gemerkt; wiederkehrende Kombinationen und die
letzte Mahlzeit lassen sich direkt wiederholen.

OpenFoodFacts-Treffer werden automatisch in die lokale DB kopiert (offline-fähig beim nächsten Mal).

### Editier- & Lösch-Aktionen
- Tap auf Eintrag → Edit-Sheet (Portionen, Kalorien, Makros anpassen)
- Swipe links → Löschen mit 4-Sekunden-Undo

### Rezepte / Meal-Templates
- Speichere wiederkehrende Mahlzeiten als Rezept (Name + Zutaten + Portionen)
- Logge mit einem Tap, optional mit Portion-Faktor (z.B. ½ Portion)
- Editierbar nachträglich (Zutaten ändern, Mengen anpassen)

### Workout-Tracking *(Hybrid)*
- **Auto-Read** aus Apple Health (Apple Watch / Strava / Whoop / etc.)
- **Smart Dedup** — wenn Strava + Whoop denselben Lauf loggen, wird nur einer gezählt (>50% Overlap → höhere Energie wins)
- **Manuell ergänzen** für Workouts ohne Tracker (MET-basiert × Körpergewicht)
- Konflikt-Warnung wenn manuelle Eingabe ein Apple-Health-Workout überlappt

### Wasser-Tracking
- Schnellwahl-Buttons (200ml / 330ml / 500ml) + Eigene Menge
- Tagesziel konfigurierbar (default 2L)
- Fortschrittsbalken auf Home

### Erinnerungen
- Tägliche Logging-Erinnerung (konfigurierbare Uhrzeit)
- Sonntag 10:00 — adaptiver Check-in-Reminder (nur wenn adaptiver Modus aktiv)
- Lokale Notifications, kein Backend nötig

### Eigene Lebensmittel-Datenbank
- Editierbar, löschbar, mit Favoriten-Markierung
- Lokal gespeichert via SwiftData (kein Backend)

### Statistiken
- Frei wählbarer Zeitraum (7T / 30T / 90T / 1J)
- Kalorien-Balkendiagramm vs. Ziel-Linie
- Makro-Trends mit gleitendem Durchschnitt
- Gewichtsverlauf mit Trend-Linie
- Zielprognose als ehrliches Zeitfenster mit sichtbarer Datenqualität statt scheinpräzisem Datum
- Wochenrückblick aus Gewichtstrend, tatsächlichen Kalorien, Aktivität und Logging-Abdeckung
- Insights: Streak, bester/schlechtester Tag, Wochentag-Heatmap, Konsistenz-Score

### Apple Health
- Schreibt Kalorien, Makros und Gewicht
- Liest Gewicht (Auto-Import aus anderen Apps), Schritte, Energieumsatz
- Optional, App funktioniert komplett ohne

### Adaptiver Modus *(Phase 2 Feature)*
Siehe nächste Sektion für Schutzmechanismen und Berechnung.

---

## Adaptiver Modus

Inspiriert von MacroFactor: Statt eines statischen Kalorienziels passt der Algorithmus dein Target wöchentlich an, basierend auf deinem realen Gewichtsverlauf und Logging-Verhalten.

### Wie es funktioniert

```
Du wiegst dich + loggst dein Essen
       ↓
EWMA-Trend-Weight (geglättet)
       ↓
14-Tage-TDEE-Schätzung + beobachtete Änderungsrate
       ↓
Sonntag: Wöchentlicher Check-in
       ↓
Empfehlung mit Forecast
       ↓
Du: Übernehmen / Editieren / Überspringen
```

### Drei Schutzschichten

1. **Confidence Gate** — Algorithmus schweigt, wenn Daten unzulänglich (< 4 Wiegungen oder < 5 Log-Tage in der Woche, oder hohe Trend-Schwankung). Lieber keine Empfehlung als eine schlechte.
2. **Forecast** — Zeigt ein realistisches Zeitfenster bis zum Ziel, basierend auf der *aktuellen* Rate. Breite und Qualitätsstufe berücksichtigen Wiegungen, Log-Tage, Trendhistorie und Ratenschwankung.
3. **Editierbar + Skip** — Du kannst die Vorschlagszahl ändern, oder die Woche komplett skippen (Krankheit, Reise, Periode).

Nach erreichtem Ziel führt die App bewusst in „Gewicht halten“ oder zu einem neuen Cut-/Aufbauziel weiter. Das alte Ziel wird dabei abgeschlossen, sodass keine veraltete Restzeit stehen bleibt.

### Die Mathematik

Alle Konstanten sind nicht magisch, sondern aus publizierten Studien (Hall et al., Stronger By Science):

- **EWMA mit adaptivem α** = `1 − 0.9^days_gap` — funktioniert sowohl für tägliches als auch wöchentliches Wiegen
- **TDEE-Backout** = `mean(cal_logged_14d) − (trend_change × 7700) / 14`
- **Ratenfehler** = `goal_rate − observed_rate`
- **Adjustment** = `Ratenfehler × 7700 / 7 × 0,5`, mit ±150 kcal pro Check-in begrenzt und auf 25-kcal-Schritte quantisiert
- **Deadband** = bei höchstens 0,10 kg/Woche Abweichung bleibt das Ziel stabil
- **Plateau-Detection** = Trend-Änderung < 0.1 kg über 28 Tage (in Cut/Bulk)

Konstante 7700 kcal/kg in Backout *und* Forward — mathematisch konsistent, second-order Effekte werden vom wöchentlichen Loop absorbiert.

### Initial-TDEE (vor 14 Tagen Daten)

Beim Aktivieren wählt die App automatisch die beste verfügbare Quelle:

| Tier | Quelle | Bedingung |
|------|--------|-----------|
| 1 | Eigene App-Daten | ≥14 Log-Tage + ≥5 Wiegungen vorhanden |
| 2 | Apple Watch (basal + active) | HealthKit Energy-Daten verfügbar |
| 3 | Schritt-basiert × Mifflin-BMR | Nur Schrittdaten verfügbar |
| 4 | Mifflin × 1.5 | Pure Fallback (kein HealthKit) |

Activity-Picker gibt's nicht — Selbstauskunft ist unzuverlässiger als echte Daten.

---

## Tech Stack

- **Sprache:** Swift 5.9+
- **UI:** SwiftUI (iOS 17 `@Observable`) mit kleinen UIKit-Bridges für Systemfunktionen
- **Persistenz:** SwiftData (rein lokal, kein Backend)
- **Charts:** Swift Charts
- **Kamera:** AVFoundation (Barcode-Scanner)
- **Health:** HealthKit
- **Min. iOS:** 17.0
- **Externe Dependencies:** keine

---

## Quickstart

```bash
# Projekt öffnen
open GabrielFuel/GabrielFuel.xcodeproj

# Build & Run
# Cmd+R in Xcode auf iOS Simulator (z.B. iPhone 17)

# Per CLI bauen
cd GabrielFuel
xcodebuild -project GabrielFuel.xcodeproj \
  -scheme GabrielFuel \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  build
```

**Vor dem ersten Run nötig:**
1. Xcode → `GabrielFuel` Target → Signing & Capabilities → Apple Developer Team setzen
2. HealthKit Capability ist bereits aktiviert
3. App-Icon liegt unter `Assets.xcassets/AppIcon.appiconset/AppIcon.png`

**Tests laufen lassen:**

Test-Target ist im Projekt registriert. ⌘U in Xcode oder per CLI:

```bash
xcodebuild test -project GabrielFuel.xcodeproj \
  -scheme GabrielFuel \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

250+ Unit-Tests plus UI-Flows decken Logging, Migration, Adaptive-Logik,
Suche, Datenqualität und den First-Launch ab. Der aktuelle Release-Status steht
in `docs/release-checklist.md`.

### Generic-food catalog

The bundled catalog (`GabrielFuel/GabrielFuel/Resources/GenericFoods.json`, 5,647 foods) is generated by `scripts/build_generic_foods.py` by merging the hand-curated core staples, curated BLS generic foods, contemporary dishes, fast-food items and packaged DACH products. Source provenance and field-level nutrition snapshots are audited by `scripts/audit_food_catalog.py`; 63 older products without exact primary sources remain in the CSV history but are excluded from the app catalog. Previously saved local foods remain available and display their provenance status. Real BLS data wins over curated estimates on a name collision. Verified GTINs are bundled for offline barcode lookup. The 500-product BILLA batch is recorded in `scripts/billa_import_batch_2026-10-03.json`; the new 209-product HOFER and 47-product Lidl batches are recorded in their respective `scripts/*_import_batch_2026-10-05.json` files. Their importers document the official extraction rules; retailer article numbers are never treated as GTINs.

**Validate committed CSV sources (read-only):**

```bash
python3 scripts/build_generic_foods.py --self-test
```

**Refresh committed CSV-backed rows without the BLS workbook:**

```bash
python3 scripts/build_generic_foods.py --refresh-curated
```

This preserves the committed BLS rows and only replaces matching core, dish,
fast-food and brand IDs. Run the deterministic audit afterwards:

```bash
python3 scripts/audit_food_catalog.py --report docs/audits/food-catalog-audit.json
```

**Full build** (requires the BLS 4.0 "Daten" Excel, which is **not committed** — CC BY 4.0, download from <https://www.blsdb.de/download>). Curation is rule-based: it keeps the generic-food BLS groups and drops the noise groups U (lab-grade meat-cut variants), X (broths/ready meals) and Y (composite dishes), then dedups by match-key:

```bash
python3 scripts/build_generic_foods.py --bls /path/to/BLS_4_0_Daten_2025_DE.xlsx
```

Attribution (required by CC BY 4.0): Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 – Deutsche Nährstoffdatenbank. Karlsruhe.

---

## Projektstruktur

```
Calory_tracker/
├── GabrielFuel/
│   ├── GabrielFuel.xcodeproj
│   └── GabrielFuel/
│       ├── GabrielFuelApp.swift        # Entry point, ModelContainer, Schema
│       ├── Models/                      # SwiftData @Model classes
│       │   ├── FoodItem.swift
│       │   ├── LogEntry.swift
│       │   ├── WeightEntry.swift
│       │   ├── UserSettings.swift       # Erweitert mit Phase-2-Feldern
│       │   ├── WeeklyCheckin.swift      # Phase 2: Adjustment-History
│       │   └── AdaptiveTypes.swift      # Phase 2: Enums + Suggestion struct
│       ├── Services/
│       │   ├── OpenFoodFactsService.swift
│       │   ├── HealthKitService.swift   # Erweitert mit basalEnergy + Aggregator
│       │   ├── NetworkMonitor.swift
│       │   └── AdaptiveAlgorithmService.swift  # Phase 2: Pure-functional Mathe
│       ├── Helpers/
│       │   ├── DateHelper.swift
│       │   ├── NutritionCalculator.swift
│       │   ├── CSVExporter.swift
│       │   ├── MifflinStJeor.swift             # Phase 2
│       │   ├── StepMultiplier.swift            # Phase 2
│       │   └── TrendWeightCalculator.swift     # Phase 2: EWMA
│       ├── ViewModels/
│       └── Views/
│           ├── Home/         # Tagesübersicht, ForecastCard, WeeklyCheckinCard
│           ├── Stats/        # Charts, AdjustmentHistory
│           ├── Settings/     # Einstellungen, CalorieGoalDetailSheet, Onboarding
│           ├── FoodDatabase/
│           └── Scanner/
├── GabrielFuelTests/         # Unit-Tests (Target ist im Projekt registriert)
├── docs/
│   └── superpowers/
│       ├── specs/            # Design-Spec für Phase 2
│       └── plans/            # Implementation-Plan für Phase 2
├── kalorientracker-brief.md  # Original v1 Spec (Phase 1 MVP)
├── NEXT_STEPS.md             # Phase 1 Hand-off Notes
└── README.md                 # Du bist hier
```

---

## Phase-Status

### ✅ Phase 1 — MVP
Vollständig: Tagesübersicht · Lebensmittel-DB · OpenFoodFacts · Barcode-Scanner · Statistiken · Gewichtsverlauf · Apple Health · CSV-Export.

### ✅ Phase 2 — Adaptiver Algorithmus
Vollständig: EWMA-Trend · 4-Tier TDEE-Schätzung · Confidence Gate · Wöchentliche Adjustments · Forecast · Plateau-Detection · TDEE-Drift-Erkennung · Edit/Skip · Audit-Trail.

### ✅ V1 Feature-Erweiterungen (post-Phase 2)
- Edit Log-Entry (Tap auf Eintrag → bearbeiten)
- First-Launch-Onboarding (6-Screen Flow mit HK + Push Permission)
- Workout-Tracking Hybrid + Smart Dedup
- Wasser-Tracking
- Push-Notifications (Daily-Reminder + Sunday-Check-in)
- Rezepte / Meal-Templates
- HealthKit-Delete-Sync (gelöschte Log-Einträge entfernen die zugehörigen HK-Samples)
- `SchemaMigrationPlan` mit expliziter `SchemaV1 → SchemaV2` Lightweight-Stage (frozen V1-Snapshot + live V2)
- Home-Widget mit Wasser-Quick-Action

### ⏳ Phase 3 — Geplant, nicht gebaut
- Tägliche variable Kalorienziele (Trainingstag = mehr kcal aus Apple Watch — bisher nur Anzeige, kein Goal-Adjustment)
- Auto-applied Re-Feed-Wochen
- Confidence-Bands im Forecast
- MAD-basierte Outlier-Detection statt STDEV
- Diet-Break-Coach
- Body-Recomp-Modus (rate=0 + Lean-Mass-Tracking)
- Sonntag-Auto-Card via `BGAppRefreshTask` (Push reicht in der Praxis, dann müsste die App nicht mehr selbst geöffnet werden)

### ⛔ Bewusst nicht im Scope
Cloud-Sync · Soziale Features · iPad-App · Apple-Watch-App · Mehrsprachigkeit · AI-Food-Scanner · Intermittent Fasting Tracker

---

## Bekannte Limits & Quirks

| Bereich | Issue | Wo gefixt werden würde |
|---------|-------|------------------------|
| Tier-2-Onboarding-Reihenfolge | Demografie wird vor HealthKit-Prompt gefragt. Bessere UX: HealthKit zuerst (wenn Apple Watch → Demografie unnötig). | `AdaptiveOnboardingTier2View.swift` |
| Sonntag-Card erscheint nicht von selbst | Check-in-Card rendert beim nächsten App-Open. Die Sonntag-10:00-Push zieht den User in die App; ein zusätzlicher BGAppRefreshTask wäre Polish. | `HomeView.shouldShowCheckinCard` |

---

## Design-Prinzipien

- **Speed first** — Mahlzeit loggen in unter 10 Sekunden
- **Offline-First** — App funktioniert komplett ohne Internet, ohne Apple Health
- **Pure-functional Algorithmus** — `AdaptiveAlgorithmService` ist ein `enum`-Namespace mit `static func`, ohne State, ohne SwiftData-Zugriffe. Komplett unit-testbar.
- **Transparent über Datenquellen** — App zeigt immer, woher der TDEE-Wert kommt (eigene Daten / Apple Watch / Schritte / Schätzung)
- **Mathematisch ehrlich** — Konstanten sind publiziert, Edge-Cases dokumentiert (siehe Spec-File)

---

## Weiterführende Dokumentation

- [Phase 2 Design-Spec](./docs/superpowers/specs/2026-05-04-adaptive-algorithm-design.md) — vollständige Mathematik, alle Edge-Cases, UI-Architektur, Decision-Rationale
- [Phase 2 Implementation-Plan](./docs/superpowers/plans/2026-05-04-adaptive-algorithm.md) — 27 Tasks, alle TDD-Patterns, exakte Code-Snippets
- [Phase 1 Original-Brief](./kalorientracker-brief.md) — ursprüngliche v1 Spec
- [Phase 1 Hand-off](./NEXT_STEPS.md) — Setup-Schritte und Test-Checklisten für den MVP
- [Release-Checkliste](./docs/release-checklist.md) — reproduzierbare Checks vor TestFlight/App Store
- [Food-Catalog-Audit](./docs/audits/food-catalog-audit-2026-08-29.md) — Quellenstatus und offene Datenlücken
