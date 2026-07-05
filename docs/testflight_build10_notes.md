# TestFlight "Was ist neu" — Build 10

Zum Einfügen in App Store Connect:

---

**Neu in diesem Build**

- Mahlzeit frei wählbar beim Loggen: oben im Log-Sheet Frühstück / Mittag / Abend / Snacks antippen — kein Zwang mehr zur Uhrzeit-Zuordnung
- Quick-Add kann jetzt auch Protein, Kohlenhydrate und Fett (nicht nur Kalorien)
- Leere Mahlzeiten zeigen "Gestern: … übernehmen" — gestriges Frühstück & Co. mit einem Tap wiederholen
- Neue österreichische Marken in der Datenbank: NÖM, Schärdinger, Ölz, Recheis, Manner, Almdudler, Rauch, S-Budget (Spar), Milfina (Hofer)
- Die Abend-Erinnerung hat jetzt einen "Jetzt loggen"-Button, der direkt das Log-Sheet öffnet
- Widget-Button öffnet das Log-Sheet jetzt zuverlässig und landet danach auf "Heute"

**Behoben**

- Adaptives Kalorienziel: Berechnung des Kalorienverbrauchs (TDEE) war bei mehreren Mahlzeiten pro Tag massiv zu niedrig
- Apple Health: gelöschte/geänderte Einträge hinterlassen keine falschen Werte mehr in Health; "Alle Daten löschen" räumt Health mit auf
- Stats: 30-Tage-Gewichtsveränderung zeigte fälschlich die Veränderung seit dem allerersten Eintrag
- "Von gestern übernehmen" konnte in Kombination mit Rückgängig einen doppelten Eintrag erzeugen
- Barcode-Scan: langsame Suchen konnten nach Tab-Wechsel das falsche Produkt loggen
- Diverse Anzeige-Fixes (umbrechende Beschriftungen, Portionsangaben wie "120Stück" → "1 Stück (120 g)")

Bitte testen: Loggen in verschiedene Mahlzeiten-Slots, Quick-Add mit Makros, Barcode-Scan, Widget-Button.

---

Interne Referenz: Commits `32576c5`…`23e8f0e` (Build 9 → 10), 19 Bugfixes aus drei Audit-Runden, 213 Unit- + 6 UI-Tests grün.
