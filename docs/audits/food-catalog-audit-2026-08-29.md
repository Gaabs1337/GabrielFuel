# Lebensmittelkatalog-Audit Österreich — 2026-08-29

## Ergebnis

Der gebündelte Katalog enthält weiterhin 4.796 Einträge. Der mechanische Audit findet keine Fehler bei IDs, Suchschlüsseln, Zahlenformaten, Wertebereichen, Basiseinheiten, Portionspaaren oder der Übereinstimmung zwischen den kuratierten CSV-Dateien und dem App-Bundle.

Von 201 kuratierten Marken- und Fast-Food-Produkten sind nun 64 exakt durch aktuelle Hersteller- oder Händlerquellen verifiziert, 135 weiterhin `unverified` und 2 `needs_recheck`. Gegenüber dem Audit vom 15. August wurden acht weitere Produkte verifiziert. Der Strict-Modus bleibt mit 137 offenen Primärquellen absichtlich rot; ungeprüfte Werte werden weiterhin weder geraten noch automatisch als korrekt behandelt.

## Korrekturen dieses Audits

| Produkt | Änderung | Primärquelle |
| --- | --- | --- |
| Ja! Natürlich Bio-Haferflocken | Salz von 0,5 g auf 0,02 g je 100 g korrigiert | BILLA Art. 00-861637 |
| S-BUDGET Toastbrot | Salz von 1,18 g auf 1,2 g je 100 g an das aktuelle Label angepasst | SPAR Art. 7088087 |
| S-BUDGET Haferflocken | uneindeutigen Eintrag auf „Kleinblatt“ festgelegt; Energie von 372 auf 378 kcal korrigiert | SPAR Art. 2020005410220 |
| Red Bull Sugarfree | nicht veröffentlichte Ballaststoffangabe entfernt | Red Bull Österreich |
| S-BUDGET Haltbare Vollmilch 3,5% | veröffentlichte 0 g Ballaststoffe ergänzt | SPAR Art. 1650259 |

Zusätzlich wurden Clever Naturjoghurt 3,6%, Ja! Natürlich Vollmilch, Ja! Natürlich Speisetopfen 20%, Red Bull Sugarfree sowie die drei S-BUDGET-Produkte mit exakter Produktidentität, Abrufdatum und strukturiertem Nährwert-Snapshot belegt. Diese Snapshots werden vom Audit nun Feld für Feld gegen die CSV geprüft; eine spätere unbelegte Werteänderung erzeugt `provenance_value_drift`.

Ja! Natürlich Speisetopfen mager bleibt trotz exakter Produktquelle `needs_recheck`: Das Label deklariert Fett nur als `<0,5 g`, während das aktuelle Katalogschema keine Ungleichheit darstellen kann und konservativ 0,5 g speichert. Der McDonald's Big Mac bleibt ebenfalls `needs_recheck`, weil die aktuelle österreichische Seite Nährwerte je 100 g, aber kein belastbares aktuelles Portionsgewicht veröffentlicht.

## Österreichischer Handelsfokus

Die acht neu verifizierten Einträge stammen aus österreichischen Primärquellen von BILLA/Ja! Natürlich, SPAR/S-BUDGET und Red Bull. Der Katalog enthält weiterhin nur wenige explizite Hofer-, Lidl-, Penny- und dm-Eigenmarken. Ohne eine aktuelle, exakt zuordenbare Händlerseite, GTIN oder ein vollständiges Labelbild wurden keine neuen Produkte und keine Werte erfunden.

Der gemeldete Lidl-Whey-Fall bleibt blockiert: Im Katalog gibt es keinen echten eindeutig identifizierten Eintrag, sondern nur eine synthetische Test-Fixture. Für eine seriöse Aufnahme werden EAN/GTIN, Frontfoto und ein scharfes Foto der vollständigen Nährwerttabelle je 100 g benötigt.

## Verbleibende Lücken

- 135 kuratierte Marken-/Restaurantprodukte besitzen noch keine exakte aktuelle Primärquelle.
- 2 Produkte sind mit Primärquelle vorhanden, aber wegen unvollständiger bzw. nicht exakt numerisch abbildbarer Angaben `needs_recheck`.
- Der historische BLS-4.0-Anteil umfasst 4.371 Einträge; die ursprüngliche Arbeitsmappe ist nicht im Repository hash-fixiert und daher noch nicht bytegenau reproduzierbar.
- Produktrezepturen und Händlerseiten können sich ändern. Das Manifest speichert Prüfzeitpunkte, ersetzt aber keinen regelmäßigen erneuten Abgleich.

## Reproduzierbare Prüfung

```sh
python3 scripts/build_generic_foods.py --self-test
python3 scripts/build_generic_foods.py --refresh-curated
python3 scripts/audit_food_catalog.py --report docs/audits/food-catalog-audit-2026-08-29.json
python3 scripts/audit_food_catalog.py --require-primary-sources
python3 -m unittest discover -s scripts/tests -v
```

Der normale Audit endet mit 0 Fehlern und 145 Warnungen: 137 offene Primärquellen, 6 erwartete Atwater-Abweichungen bei Alkohol und 2 erlaubte Deduplikationen. Die Python-Regressionssuite umfasst 5 Tests und ist vollständig grün.
