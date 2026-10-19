# SPAR, HOFER und Lidl – Produktdatenprüfung (5. Oktober 2026)

## Eingebundene Produkte

| Händler | Gewünscht | Neu und primärquellengeprüft | Quelle | Grenze |
| --- | ---: | ---: | --- | --- |
| HOFER | 500 | 209 | Offizielle Eigenmarke „Zurück zum Ursprung“; 345 Produktseiten geprüft | Weitere HOFER-Produktseiten enthalten überwiegend keine Nährwerte pro 100 g/ml; widersprüchliche und unklare Werte wurden ausgeschlossen. |
| Lidl Österreich | 500 | 47 | Offizielle Lidl-AT-Sitemap; 675 Produktseiten geprüft | Nur 62 Seiten enthielten vollständige Nährwerte; nach Dubletten bleiben 47 neue Produkte. |
| SPAR Österreich | 500 | 0 | Offizielle Produktwelt-Sitemap und Produkt-API identifiziert | Die Produkt-API antwortete nach wenigen Abrufen mit HTTP 429 und `Retry-After: 3552` Sekunden. Der Import wurde gestoppt. |

Der Katalog stieg von 5.454 auf **5.710** Einträge. Die 256 neuen Produkte besitzen eine offizielle Produktseite und einen gespeicherten Nährwert-Snapshot. Der Daten-Audit meldet **0 Fehler**. Bei HOFER und Lidl wurde kein alkoholisches Getränk hinzugefügt.

Der finale iPhone-17-Simulatorlauf bestand **271 von 271 iOS-Tests** ohne Skip. Alle **19 Skript-Tests** und der Katalog-Self-Test bestanden; der iOS-Release-Build war erfolgreich.

## Qualität und offene Punkte

- Die Zahl 500 pro Händler wurde nicht erreicht. Es wurden keine Produkte oder Nährwerte erfunden und keine Händlerartikelnummern als GTIN übernommen.
- Der HOFER-Batch umfasst 209 von 345 Seiten. Unter den ausgeschlossenen Seiten waren 32 mit widersprüchlichen Lieferantenwerten und 15 ohne eindeutige Bezugsmenge.
- Der Lidl-Batch umfasst 47 Produkte, überwiegend Backshopartikel; diese Teilquelle bildet das restliche Lidl-Sortiment nicht ab.
- Für SPAR liegt ein Importskript mit offizieller API und Sitemap vor. Es stoppt bei der Ratenbegrenzung; ein späterer Abruf muss die vom Server vorgegebene Wartezeit einhalten.
- Die 134 älteren unbestätigten und zwei erneut zu prüfenden kuratierten Produkte bleiben im Katalog ausdrücklich so gekennzeichnet.

## Artefakte und Quellen

- `scripts/hofer_import_batch_2026-10-05.json`, `scripts/import_staging_hofer.json`, `scripts/import_hofer_products.py`
- `scripts/lidl_import_batch_2026-10-05.json`, `scripts/import_staging_lidl.json`, `scripts/import_lidl_products.py`
- `scripts/import_spar_products.py`
- `docs/audits/food-catalog-audit-2026-10-05.json`
- `docs/audits/alcohol-catalog-audit-2026-10-05.md`
- HOFER-Eigenmarke: https://www.zurueckzumursprung.at/sitemap.xml
- Lidl-Sitemap: https://www.lidl.at/p/export/AT/de/product_sitemap.xml.gz
- SPAR-Produktwelt-Sitemap: https://www.spar.at/index.sitemap.produktwelt-sitemap.xml
