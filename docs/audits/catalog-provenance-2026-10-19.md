# Katalogherkunft und Alkohol, 19. Oktober 2026

## Prüfung der 134 Altprodukte

Von den 134 zuvor quellenlosen Einträgen sind nach der erneuten Online-Prüfung **71** für eine exakt benannte Produktvariante mit Nährwerten pro 100 g oder 100 ml belegt. Weitere **63** bleiben in den CSV-Quelldateien, sind aber aus dem App-Bundle ausgeschlossen. Bereits lokal gespeicherte Einträge bleiben erhalten und erscheinen als „Alter Katalogeintrag“. Die [Einzelliste](legacy-products-review-2026-10-19.csv) dokumentiert alle Entscheidungen; die [Namensliste](unverified-legacy-products-2026-10-19.md) zeigt die 63 offenen Produkte. Die Detailprüfungen für [Gastronomie](gastronomy-review-2026-10-19.json), [Milchprodukte und Handel](dairy-review-2026-10-19.json) sowie [Sporternährung](sports-review-2026-10-19.json) nennen Quellen und konkrete Ausschlussgründe.

| Status im Bundle | Anzahl |
| --- | ---: |
| BLS-Referenzwert | 4.371 |
| Produktquelle geprüft | 1.050 |
| Prüfung offen | 2 |
| Kuratierter Richtwert | 224 |
| **Gesamt** | **5.647** |

Die erneute Runde hat 25 zusätzliche Produkte belegt und korrigiert. Mehrdeutige Geschmacksrichtungen, historische Rezepturen, fehlende Bezugsgrößen und Nährwerte für zubereitete statt trockene Produkte zählen nicht als Beleg für den ursprünglichen Eintrag. Bei datierten Händlerrezepturen steht die Variante im Namen. Der Katalog-Audit meldet null mechanische Fehler; 63 zurückgestellte Produkte und zwei Sonderfälle bleiben für den strikten Primärquellenmodus offen.

## Korrigierte Sonderfälle

- **McDonald’s Big Mac:** Aktuelle österreichische Produktseite gibt pro 100 g 231 kcal, 11 g Eiweiß, 18 g Kohlenhydrate, 12 g Fett, 3,7 g Zucker, 1,7 g Ballaststoffe und 0,97 g Salz an. Diese Werte stehen nun im Katalog. Das alte Stückgewicht von 232 g ist nicht belegt; die Standardmenge ist daher explizit 100 g. Die Seite nennt 544 kcal pro Portion, aber keine exakte Portionsmasse. Status bleibt `needs_recheck`.
- **Ja! Natürlich Speisetopfen mager:** Aktuelles BILLA-Etikett nennt 70 kcal und 250 g Packungsinhalt. Es deklariert Fett als **<0,5 g** pro 100 g. Das Datenmodell kann keine Ungleichheit speichern; der bisherige exakte Wert 0,5 g wurde daher entfernt. Status bleibt `needs_recheck`.

## Alkohol

Alle neun kuratierten Getränke bleiben Schätzwerte pro 100 ml; die kcal berücksichtigen Alkohol und dürfen nicht allein aus Protein, Kohlenhydraten und Fett berechnet werden. Für die drei gemischten Getränke ist die voreingestellte Flüssigkeitsmenge jetzt an einer konkreten Herstellerrezeptur ausgerichtet:

| Getränk | Rezeptur ohne Eis/Garnitur | Standardmenge | Status der Nährwerte |
| --- | --- | ---: | --- |
| Aperol Spritz | 90 ml Prosecco, 60 ml Aperol, 30 ml Soda | 180 ml | Schätzwert |
| Hugo (St-Germain) | 40 ml Holunderblütenlikör, 60 ml Prosecco, 60 ml Soda | 160 ml | Schätzwert |
| Gin Tonic (Tanqueray) | 50 ml Gin, 150 ml Tonic | 200 ml | Schätzwert |

Die Rezeptquellen belegen die Mischverhältnisse und Mengen, **nicht** die hinterlegten kcal/Makros. Bei Bier, Wein und Prosecco hängen die tatsächlichen Werte von Sorte und Produkt ab. Für exaktes Tracking sollte ein etikettiertes Produkt gewählt werden. Die BLS-Alkoholeinträge behalten ihre Bezugsmenge 100 g und werden nicht zu ml umetikettiert.

## Primärquellen

- [BLS 4.0, Max Rubner-Institut](https://blsdb.de/download)
- [McDonald’s Österreich, Big Mac](https://www.mcdonalds.at/produkt/big-mac)
- [BILLA, Ja! Natürlich Speisetopfen mager](https://shop.billa.at/produkte/ja-natuerlich-speisetopfen-mager-00402249/)
- [Aperol Spritz Rezept](https://www.aperol.com/en-us/aperol-spritz-cocktail/)
- [St-Germain Hugo Spritz Rezept](https://www.shopuk.stgermainliqueur.com/pages/st-germain-hugo-spritz-cocktail)
- [Tanqueray Gin Tonic Rezept](https://www.tanqueray.com/en-gb/cocktails/gin-and-tonic-tanqueray-london-dry)
- [EU-Verordnung 1169/2011, Anhang XIV](https://eur-lex.europa.eu/legal-content/EN/ALL/?uri=CELEX%3A32011R1169)
