# GabrielFuel Release-Checkliste

Stand: 20.10.2026 · Version 1.0 · Build 13 (Vorbereitung)

## Build 13: noch vor dem TestFlight-Upload

- [x] App und Widget auf Version 1.0 / Build 13 gesetzt.
- [x] Generischer Debug-iOS-Build nach den Log-Änderungen erfolgreich (ohne Codesignierung).
- [x] Generischer Release-iOS-Build ohne Codesignierung erfolgreich.
- [x] Katalog-Audit: 5.647 Bundle-Einträge, 0 Fehler; 140 dokumentierte Hinweise (Quellenlücken, Quarantäne und Nährwert-Plausibilität).
- [ ] Archiv erstellen und validieren.
- [ ] Aktuelle Unit-/UI-Tests ausführen. Die 253 Unit-Tests und 14 UI-Flows stammen aus dem historischen Build-12-Lauf und gelten nicht als Build-13-Nachweis.
- [ ] Auf einem Gerät und bei Upgrade von Build 12 prüfen: Auswahl abbrechen, Katalog-/OFF-Produkt auswählen, Portion erneut öffnen, Batch speichern, Save-Fehler und erneuten Versuch.
- [ ] App-Store-Connect-Export: Developer-Account und gültige Apple-Distribution-Identität in Xcode prüfen. Bei Build 12 war der Export durch fehlendes Konto/Zertifikat blockiert; den Status für Build 13 neu feststellen.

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
- [ ] Katalog-/OFF-Treffer nur öffnen und abbrechen: kein neues lokales Produkt. Auswahl leeren: kein neues Produkt. Nach erfolgreichem Batch: genau ein Produkt und ein Log pro Auswahl.
- [ ] Bereits ausgewählte Portion erneut öffnen: Menge bleibt vorausgewählt; Änderung ersetzt die Auswahl. VoiceOver nennt Auswahl statt sofortiges Loggen.
- [ ] Prognose bei dichter und dünner Datenlage: plausibles Zeitfenster und passende Qualitätsstufe.
- [ ] Wochenrückblick: Gewicht, Kalorien, Aktivität und Datenabdeckung sind konsistent; keine unzulässige Kausalbehauptung.
- [ ] Zielgewicht in Cut und Bulk erreichen/überschreiten: keine falsche ETA; „Gewicht halten“ und „Neues Ziel“ schließen den alten Zustand sauber ab.
- [ ] Adaptive Empfehlung mit schnellerer und langsamerer Rate plausibilisieren.
- [ ] Apple Health: Freigabe erlaubt/abgelehnt, Workout speichern/löschen, keine Doppelzählung.
- [ ] Widget installieren, Wasser-Quick-Action und Deep Link prüfen.
- [ ] Light/Dark Mode, größte Dynamic-Type-Stufe und VoiceOver-Basics prüfen.

## App Store Connect / TestFlight

- [ ] Xcode → Settings → Accounts: Team `AM9JY22ZK6` angemeldet; „Manage Certificates“ zeigt eine gültige Apple-Distribution-Identität.
- [ ] „Was ist neu“ aus `docs/testflight_build13_notes.md` übernehmen.
- [ ] Privacy-Angaben gegen `PrivacyInfo.xcprivacy` und tatsächliche Datenflüsse prüfen.
- [ ] OpenFoodFacts-Übertragung in Datenschutztext/Metadaten nennen.
- [ ] Export-Compliance: `ITSAppUsesNonExemptEncryption = NO` im gebauten Info.plist bestätigen.
- [ ] App, Widget, dSYMs und Privacy Manifest im Archive kontrollieren.
- [ ] Auf mindestens einem realen iPhone installieren und Kamera, HealthKit, Notifications sowie Widget testen.

## Stop-Kriterien

Nicht hochladen bei Datenverlust, fehlgeschlagener Migration, Crash beim First Launch,
falscher adaptiver Vorzeichenlogik, falscher Ziel-ETA oder rotem Release-Build/Test.
