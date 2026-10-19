# GabrielFuel Release-Checkliste

Stand: 30.08.2026 · Version 1.0 · Build 12

## Aktueller Build-12-Stand

- [x] Release-Archiv erfolgreich gebaut und von Xcode für den Store validiert.
- [x] App und Widget tragen Version 1.0 / Build 12.
- [x] 253 Unit-Tests und 14 UI-Flows ohne Fehler.
- [x] Privacy Manifest, App-/Widget-dSYMs und `ITSAppUsesNonExemptEncryption = NO` im Archiv bestätigt.
- [x] Food-Self-Test, 5 Python-Regressionsprüfungen und normaler Katalog-Audit ohne Fehler.
- [ ] App-Store-Connect-Export: In Xcode erneut mit dem Developer-Account anmelden und eine automatisch verwaltete Apple-Distribution-Identität laden. Der Export ist aktuell ausschließlich durch `No Accounts` / `No signing certificate "iOS Distribution" found` blockiert.
- [ ] Upgrade-Smoke-Test und Geräte-Smoke-Test wie unten beschrieben durchführen.

## Vor jedem Build

- [ ] Keine ungeklärten Schemaänderungen: altes Schema einfrieren, neue `VersionedSchema`-Version ergänzen und Migration testen.
- [ ] Buildnummer für App und Widget identisch erhöhen.
- [ ] `git diff --check` ohne Whitespace-Fehler.
- [ ] Food-Katalog reproduzierbar bauen und auditieren:

```bash
python3 scripts/build_generic_foods.py --self-test
python3 -m unittest discover -s scripts/tests -p 'test_*.py'
python3 scripts/audit_food_catalog.py --report docs/audits/food-catalog-audit-latest.json
```

- [ ] Unit-Tests auf einem aktuellen iPhone-Simulator ausführen.
- [ ] UI-Flows inklusive `-uiTestFreshInstall` ausführen.
- [ ] Debug und Release kompilieren; Archive validieren und exportieren.

## Manuelle Smoke-Tests

- [ ] Upgrade über den vorherigen TestFlight-Build: bestehende Logs, Rezepte, Gewicht, Einstellungen und Favoriten bleiben erhalten.
- [ ] Frische Installation: alle sechs Onboarding-Seiten, Überspringen und Abschluss.
- [ ] Loggen über Verlauf, Suche, Barcode, Quick-Add und gespeicherte Mahlzeit.
- [ ] Mehrfach-Composer, Rückgängig, letzte Mahlzeit und häufige Kombination testen.
- [ ] Prognose bei dichter und dünner Datenlage: plausibles Zeitfenster und passende Qualitätsstufe.
- [ ] Wochenrückblick: Gewicht, Kalorien, Aktivität und Datenabdeckung sind konsistent; keine unzulässige Kausalbehauptung.
- [ ] Zielgewicht in Cut und Bulk erreichen/überschreiten: keine falsche ETA; „Gewicht halten“ und „Neues Ziel“ schließen den alten Zustand sauber ab.
- [ ] Adaptive Empfehlung mit schnellerer und langsamerer Rate plausibilisieren.
- [ ] Apple Health: Freigabe erlaubt/abgelehnt, Workout speichern/löschen, keine Doppelzählung.
- [ ] Widget installieren, Wasser-Quick-Action und Deep Link prüfen.
- [ ] Light/Dark Mode, größte Dynamic-Type-Stufe und VoiceOver-Basics prüfen.

## App Store Connect / TestFlight

- [ ] Xcode → Settings → Accounts: Team `AM9JY22ZK6` angemeldet; „Manage Certificates“ zeigt eine gültige Apple-Distribution-Identität.
- [ ] „Was ist neu“ aus `docs/testflight_build12_notes.md` übernehmen.
- [ ] Privacy-Angaben gegen `PrivacyInfo.xcprivacy` und tatsächliche Datenflüsse prüfen.
- [ ] OpenFoodFacts-Übertragung in Datenschutztext/Metadaten nennen.
- [ ] Export-Compliance: `ITSAppUsesNonExemptEncryption = NO` im gebauten Info.plist bestätigen.
- [ ] App, Widget, dSYMs und Privacy Manifest im Archive kontrollieren.
- [ ] Auf mindestens einem realen iPhone installieren und Kamera, HealthKit, Notifications sowie Widget testen.

## Stop-Kriterien

Nicht hochladen bei Datenverlust, fehlgeschlagener Migration, Crash beim First Launch,
falscher adaptiver Vorzeichenlogik, falscher Ziel-ETA oder rotem Release-Build/Test.
