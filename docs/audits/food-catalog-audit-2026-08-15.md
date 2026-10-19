# Lebensmittelkatalog-Audit Österreich — 2026-08-15

## Ergebnis

Der gebündelte Katalog enthält 4.796 Einträge. Der mechanische Audit findet keine Fehler bei IDs, Swift-Suchschlüsseln, Zahlenformaten, Wertebereichen, Basiseinheiten, Portionspaaren, Zucker/Kohlenhydraten oder der Übereinstimmung zwischen kuratierten CSV-Dateien und dem App-Bundle.

Die Primärquellenprüfung ist bewusst nicht als vollständig abgeschlossen markiert: Von 201 kuratierten Marken- und Fast-Food-Produkten sind 56 exakt über Hersteller- oder Händlerquellen verifiziert, 144 weiterhin `unverified` und der McDonald's Big Mac `needs_recheck`. Der Strict-Modus des Audit-Skripts schlägt deshalb mit 145 offenen Quellenlücken fehl. Bestehende Werte ohne eindeutigen Beleg wurden nicht verändert oder geschätzt.

## Umfang und Herkunft

| Teilkatalog | Einträge |
| --- | ---: |
| Bundeslebensmittelschlüssel 4.0 | 4.371 |
| App-Kerndaten | 7 |
| Gerichte | 217 im Bundle (219 CSV-Zeilen, 2 erlaubte Deduplikationen) |
| Fast Food | 46 |
| Markenprodukte | 155 |
| Gesamt | 4.796 |

Die beiden bewusst deduplizierten CSV-Einträge sind `dish-orangensaft` → `F603600` und `dish-wienerwuerstchen` → `W211200`. Sie sind im Quellenmanifest als Allowlist hinterlegt.

Der Katalog enthält 4.371 BLS-4.0-Zeilen. Die originale BLS-Arbeitsmappe ist im Repository jedoch nicht vorhanden; deshalb kann der historische BLS-Anteil noch nicht bytegenau aus einer hash-fixierten Rohdatei neu erzeugt werden. Der neue Modus `--refresh-curated` aktualisiert ausschließlich die vorhandenen kuratierten Zeilen im vollständigen Bundle und bewahrt den BLS-Anteil.

## Korrekturen aus exakten Primärquellen

19 Produktzeilen wurden anhand aktueller, exakt zuordenbarer Hersteller- oder Händlerangaben korrigiert: Clever Frischkäse Kräuter und Spaghetti; Red Bull Original; acht Alpro-Produkte; Oatly Barista; fünf Barilla-Produkte; Schärdinger Teebutter und Gouda. Geändert wurden nur Werte, die sich eindeutig auf die konkrete Sorte beziehen. Das Quellenmanifest enthält je Produkt URL, Prüfstatus, Evidenz und Prüfdatum.

Nicht korrigiert wurden insbesondere Produkte mit Bereichsangaben (`<0,5`), mehreren möglichen Artikelnummern oder nicht eindeutig benannter Variante, etwa Rauch Orangensaft, Clever Hörnchen, S-Budget Haferflocken und Ja! Natürlich Vollmilch.

Die vorhandenen expliziten österreichischen Handelsmarken verteilen sich derzeit auf Clever (22), Ja! Natürlich (6), BILLA (1), S-Budget (3), Milfina (1) und Milbona/Lidl (3). Im kuratierten CSV gibt es derzeit keine eigenständigen, eindeutig benannten SPAR-, Hofer-, Penny- oder dm-Produkte; daher wurden dafür keine neuen Produkte ohne Primärbeleg erfunden.

## Lidl-Whey

Im echten Produktkatalog existiert kein eindeutig identifizierbarer Lidl-Whey-Eintrag. Der einzige Treffer im Repository ist eine synthetische Suchtest-Fixture mit Platzhalter-Barcode und absichtlich unrealistischen Werten; sie ist keine Produktquelle und wurde nicht in den Katalog übernommen.

Die geprüften offiziellen Lidl-Seiten belegen lediglich unterschiedliche Whey-Angebote, aber keine vollständige, eindeutig GTIN-verknüpfte Nährwerttabelle für genau das gemeinte österreichische Produkt. Der Vorgang bleibt daher `blocked_missing_identity_and_primary_nutrition`.

Für eine belastbare Korrektur werden benötigt:

- die 13-stellige EAN/GTIN,
- ein scharfes Foto der vollständigen Nährwerttabelle je 100 g,
- ein Frontfoto mit Marke, Produktlinie, Geschmack und Nettogewicht,
- idealerweise Kaufland Österreich und Kaufzeitraum.

## Reproduzierbarer Audit

```sh
python3 scripts/build_generic_foods.py --self-test
python3 scripts/build_generic_foods.py --refresh-curated
python3 scripts/audit_food_catalog.py --report docs/audits/food-catalog-audit-2026-08-15.json
python3 scripts/audit_food_catalog.py --require-primary-sources
python3 -m unittest discover -s scripts/tests -v
```

Der normale Audit endet mit 0 Fehlern und 153 transparenten Warnungen: 145 offene Primärquellen, 6 erwartete Atwater-Abweichungen bei Alkohol und 2 erlaubte Deduplikationen. Der Strict-Modus ist als Freigabegate gedacht und bleibt rot, solange nicht alle 201 kuratierten Produkte exakt belegt sind.

## Test- und Build-Ergebnisse

- Python-Regressionssuite: 4/4 bestanden.
- Xcode Build: erfolgreich.
- Unit-/Integrationstests: 234 ausgeführt, 1 übersprungen, 0 fehlgeschlagen.
- UI-Tests: 10 ausgeführt, 3 bestehende Fehler in `test_tabs_load_without_crashing`, `test_todayEntry_opensEditSheet` und `test_yesterdayEntry_opensWithStoredPortion`. Die Fehler betreffen Navigation/Testdaten und die Wiederherstellung einer Portionsmenge, nicht den Lebensmittelkatalog. Sie wurden zur Wahrung nicht zugehöriger Änderungen nicht im Audit behoben.

Das maschinenlesbare Detailergebnis steht in `food-catalog-audit-2026-08-15.json`; die vollständige, pro Produkt auswertbare Provenienz in `scripts/food_catalog_sources.json`.
