# GEWICHT-Karte — Premium-Redesign (Home)

**Datum:** 2026-05-26
**Scope:** Nur `WeightTrackingCard` auf der Home-Seite. `AddWeightSheet` bleibt unverändert. Keine Änderungen am Open-Food-Facts-Code.

## Ziel

Die inline „GEWICHT"-Karte auf Home (`Views/Home/WeightTrackingCard.swift`) zu einem hochwertigen Schaustück machen: klare Hierarchie mit Hero-Zahl, 30-Tage-Sparkline, verbundene Glow-Stepper und optionaler Ziel-Fortschrittsbalken. Funktional bleibt alles erhalten (optimistisches Update, 0,5s-Debounce, HealthKit-Sync, Tap → `AddWeightSheet`).

## Layout (4 Zeilen)

1. **Kopfzeile:** `GEWICHT` (SeaGlass, `.appPill`, tracking 1.5) links · „Heute gewogen"/„Vor N Tagen gewogen" (`.appCaption`, `textTertiary`) rechts. Der `lastWeighedText` wandert von unten nach oben rechts.
2. **Hero-Zeile:** große Gewichtszahl + Einheit „kg" · Trend-Pill · Spacer · Stepper-Pille.
3. **Sparkline:** 30-Tage-Verlauf über die volle Breite, ~64pt hoch, mit dezentem „30 TAGE"-Label oben rechts.
4. **Ziel-Zeile (optional):** „Ziel X kg" · dünner Fortschrittsbalken · Restdistanz „noch ±Y kg". Wird komplett ausgeblendet, wenn kein `targetWeightKg` gesetzt ist.

## Komponenten & Datenquellen

### Hero-Zahl
- Wert: bestehendes `displayedWeight` (`localWeight ?? latest?.weight`).
- Darstellung: SF Pro Rounded, ~40pt, `.heavy`; Einheit „kg" kleiner (~20pt, `textSecondary`).
- Tap öffnet weiterhin `AddWeightSheet` (`showAddWeightSheet = true`).
- `contentTransition(.numericText())` bleibt für animierte Ziffernwechsel.
- Zahlenformat: weiterhin `String(format: "%.1f", weight)` (Punkt-Dezimaltrennung, konsistent mit dem Rest der App). Lokalisierung auf Komma ist bewusst **out of scope**.

### Trend-Pill
- Unverändert übernehmen: bestehende `trend7dKg`-Berechnung und die goal-mode-bewusste Färbung (`trendPill(_:)`). Nur Positionierung neben der Hero-Zahl.

### Stepper-Pille (Variante 2 „Glow")
- Verbundenes Kapsel-Element [ − | + ] statt zwei loser Kreise.
- Maße: je Button 54×48pt; Glyphen ~26pt `.heavy`.
- Stil: vertikaler SeaGlass-Verlauf (≈0.26→0.14 Deckkraft), Haarlinien-Rand (SeaGlass ≈0.45), weicher Glow (`shadow` SeaGlass, radius ≈18, opacity ≈0.30), aufgehelltes Icon (helleres SeaGlass). 0,75pt Trennlinie in der Mitte.
- Aktion: bestehendes `adjust(by:)` (−0,1 / +0,1) inkl. Haptik und Debounce-Persist bleibt unverändert.

### Sparkline (Swift Charts)
- Fenster: letzte 30 Tage. Aus `weightEntries` chronologisch sortiert filtern.
- **Roh-Punkte:** tatsächliche Wägungen im Fenster als dezente Punkte (`textPrimary`, opacity ≈0.35); der jüngste Punkt betont in SeaGlass.
- **Trendlinie:** EWMA aus dem bestehenden `TrendWeightCalculator.computeTrend(weighings:)`, auf das 30-Tage-Fenster gefiltert, in SeaGlass mit `catmullRom`-Interpolation + Flächenverlauf darunter (SeaGlass-Gradient nach transparent) — analog zu `WeightChartView`.
- **Y-Skala:** automatisch an die sichtbaren Werte angepasst (kein fixes Domain).
- Achsen/Gitter ausgeblendet (reine Sparkline, keine Beschriftung außer „30 TAGE"-Label).

### Ziel-Balken (optional)
- Nur wenn `settings.targetWeightKg != nil`.
- Referenz-Start: frühester `WeightEntry` (lifetime). Aktuell: `displayedWeight`.
- Fortschritt: `clamp((current − start) / (target − start), 0…1)`. Funktioniert für Cut (Ziel < Start) und Bulk (Ziel > Start) gleichermaßen.
- Restdistanz: `target − current`, vorzeichenbehaftet, als „noch ±Y kg" (`.appCaption`).
- Ausblenden, wenn `|target − start| < 0.1` (kein sinnvoller Fortschritt darstellbar).

## Zustände (States)

- **Kein Gewicht (leer):** bestehende „Erstes Gewicht eintragen"-CTA bleibt unverändert. Keine Sparkline, kein Ziel-Balken.
- **1 Wägung:** Hero-Zahl + Stepper; Sparkline ausgeblendet (nichts Sinnvolles zeichenbar). Trend-Pill erscheint erst, wenn `trend7dKg` vorhanden.
- **2–4 Wägungen (lifetime):** EWMA-Trend liefert noch nichts (`computeTrend` braucht ≥5). Sparkline zeigt eine einfache Linie durch die Roh-Punkte des Fensters (ohne EWMA) + Punkte.
- **≥5 Wägungen:** volle EWMA-Trendlinie + Roh-Punkte.
- **Kein Ziel gesetzt:** Ziel-Zeile entfällt.

Schwelle für sichtbare Sparkline: mindestens 2 Punkte im 30-Tage-Fenster, sonst Zeile ausblenden.

## Wiederverwendung / unverändert

- `TrendWeightCalculator` (EWMA) — unverändert genutzt.
- `adjust(by:)`, `persistWeight(_:)`, Debounce-Task, `onDisappear`-Flush, HealthKit-Sync — unverändert.
- `premiumCard()`-Chrome, Farb-/Font-Tokens aus `AppTheme`.
- Tap auf Hero-Zahl → `AddWeightSheet` — unverändert.

## Barrierefreiheit

- Hero-Zahl: bestehendes Accessibility-Label beibehalten („Aktuelles Gewicht: … Tippen für freie Eingabe.").
- Stepper-Buttons: Labels „Gewicht verringern" / „Gewicht erhöhen" beibehalten.
- Sparkline: als dekorativ markieren oder kurzes Label „Gewichtsverlauf 30 Tage"; nicht fokussierbare Einzelpunkte.
- Ziel-Balken: Label „Ziel X kg, noch Y kg".

## Testing / Verifikation

- Build + im Simulator visuell prüfen (Dark **und** Light Mode — Tokens sind adaptiv).
- Zustände durchspielen: 0 / 1 / 3 / ≥5 Wägungen; mit und ohne `targetWeightKg`.
- Stepper: ±0,1 funktioniert, Haptik, Debounce-Persist landet, HealthKit-Sync unverändert.
- Trend-Pill-Färbung in beiden Goal-Modes (Cut/Bulk) korrekt.
- Sparkline-Y-Skala passt sich an, jüngster Punkt betont.

## Out of Scope

- `AddWeightSheet` (Eingabe-Modal) — bleibt wie es ist.
- Open-Food-Facts-Robustheit (Retry/Timeout) — separate Änderung.
- Lokalisierung der Dezimaltrennung.
