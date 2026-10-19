# Alkohol im Lebensmittelkatalog – Kurzaudit (5. Oktober 2026)

## Prüfumfang

- 119 Einträge der BLS-Gruppe P (alkoholische und verwandte Getränke), davon sieben ausdrücklich als alkoholfrei oder 0,0 % vol bezeichnet. Alle 119 haben einen kcal-Wert und die BLS-Bezugsmenge **100 g**; diese Werte dürfen ohne Dichteangabe nicht stillschweigend zu 100 ml umetikettiert werden.
- Neun zusätzlich kuratierte Getränke in `scripts/dishes_zeitgeist.csv`: Aperol Spritz, Hugo, Gin Tonic, Pils, Weißbier, Radler, Rotwein, Weißwein und Prosecco. Sie sind auf **100 ml** bezogen und besitzen eine Glasportion.

## Befund

Die App speichert die angegebenen kcal direkt. Sie berechnet Getränkeenergie nicht aus den drei Makronährstoffen. Das ist für Alkohol erforderlich: Ethanol liefert gemäß Anhang XIV der EU-Verordnung 1169/2011 **7 kcal/g** zusätzlich zu Eiweiß, Kohlenhydraten und Fett. Dass bei alkoholischen Getränken die kcal deutlich über `4 × Eiweiß + 4 × Kohlenhydrate + 9 × Fett` liegen, ist daher allein kein Datenfehler. Der vorhandene CSV-Audit weist sechs dieser Abweichungen als `atwater_alcohol` aus.

Die neun kuratierten Getränke haben **keine produktspezifische Primärquelle oder festgelegte Rezeptur**. Ihre Werte sind als grobe Varianten zu behandeln. Besonders stark weichen die Schätzungen für Hugo (90 kcal/100 ml) und Gin Tonic (80 kcal/100 ml) von den BLS-Referenzeinträgen (38 bzw. 55 kcal/100 g) ab. Wegen unterschiedlicher Rezepturen und der Bezugsmenge g gegenüber ml beweist dieser Vergleich keinen Einzelwertfehler. Für eine verlässliche Glasangabe müssen Mischverhältnis, Alkoholgehalt und Portionsgröße dokumentiert werden. Der derzeitige Eintrag Aperol Spritz ergibt bei der voreingestellten 200-ml-Portion 240 kcal; für Hugo 180 kcal/200 ml und Gin Tonic 200 kcal/250 ml. Diese Portionswerte sollten nicht als verifizierte Standardrezepte präsentiert werden.

## Konsequenz für neue Supermarktprodukte

Alkoholische SPAR-, HOFER- und Lidl-Produkte werden nur als quellengeprüft importiert, wenn die offizielle Produktseite einen expliziten kcal-Wert pro 100 g oder 100 ml liefert. Alkoholkalorien werden nicht aus Makros oder aus `% vol` rekonstruiert. Die Bezugsmenge bleibt exakt wie auf der Quelle angegeben.

Die am 5. Oktober eingebundenen 209 HOFER- und 47 Lidl-Produkte enthalten kein alkoholisches Getränk. Der Katalog-Audit bleibt nach ihrem Import bei sechs `atwater_alcohol`-Hinweisen. Ein zusätzlicher Atwater-Hinweis betrifft BIO-Wachtelbohnen mit nicht ausgewiesenen Ballaststoffen; er ist kein Alkoholbefund.

## Quellen

- Bundeslebensmittelschlüssel 4.0: die im Bundle enthaltenen Datensätze mit `P`-Kennung; Datenquelle und Lizenz siehe `README.md`.
- Verordnung (EU) Nr. 1169/2011, Anhang XIV: https://eur-lex.europa.eu/legal-content/EN/ALL/?uri=CELEX%3A32011R1169
