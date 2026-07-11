# TestFlight "Was ist neu" — Build 11

Zum Einfügen in App Store Connect:

---

**Neu in diesem Build**

- Mahlzeit frei wählbar beim Loggen: oben im Log-Sheet Frühstück / Mittag / Abend / Snacks antippen — kein Zwang mehr zur Uhrzeit-Zuordnung
- Quick-Add kann jetzt auch Protein, Kohlenhydrate und Fett (nicht nur Kalorien)
- Leere Mahlzeiten zeigen "Gestern: … übernehmen" — gestriges Frühstück & Co. mit einem Tap wiederholen
- Alte Einträge direkt wiederverwenden: Eintrag von gestern antippen → "Heute mit dieser Menge loggen"
- Suche versteht österreichische Begriffe: Topfen, Erdäpfel, Paradeiser, Faschiertes, Semmel, Marille, Schlagobers …
- Suche zeigt Treffer sofort (ohne "Zuletzt verwendet" davor); Produktsuche findet jetzt auch AT/CH-Produkte und zeigt Marken klarer
- Neue österreichische Marken in der Datenbank: NÖM, Schärdinger, Ölz, Recheis, Manner, Almdudler, Rauch, S-Budget (Spar), Milfina (Hofer)
- Einmal gescannte Barcodes funktionieren ab jetzt auch offline
- Die Abend-Erinnerung hat jetzt einen "Jetzt loggen"-Button, der direkt das Log-Sheet öffnet
- Widget-Button öffnet das Log-Sheet jetzt zuverlässig und landet danach auf "Heute"
- Der Einstellungen-Tab heißt jetzt "Mehr"; besser lesbare Beschriftungen im Dark Mode

**Behoben**

- Einträge reagierten teils nicht auf Antippen (drei Ursachen: Zeilen über der Tab-Bar, versehentlicher Tageswechsel beim Scrollen, Antipp-Fläche für VoiceOver kaputt) — jetzt öffnet jeder Eintrag zuverlässig sein Bearbeiten-Blatt
- Adaptives Kalorienziel: Berechnung des Kalorienverbrauchs (TDEE) war bei mehreren Mahlzeiten pro Tag massiv zu niedrig
- Apple Health: gelöschte/geänderte Einträge hinterlassen keine falschen Werte mehr in Health; "Alle Daten löschen" räumt Health mit auf
- Stats: 30-Tage-Gewichtsveränderung zeigte fälschlich die Veränderung seit dem allerersten Eintrag
- "Von gestern übernehmen" konnte in Kombination mit Rückgängig einen doppelten Eintrag erzeugen
- Barcode-Scan: langsame Suchen konnten nach Tab-Wechsel das falsche Produkt loggen
- Diverse Anzeige-Fixes (umbrechende Beschriftungen, Portionsangaben wie "120Stück" → "1 Stück (120 g)", oranger Button)

Bitte testen: Eintrag antippen & bearbeiten, gestrigen Eintrag "heute loggen", Suche mit österreichischen Begriffen (Topfen, Erdäpfel), Barcode zweimal scannen (zweites Mal offline), Widget-Button.

---

Interne Referenz: Commits `32576c5`…HEAD (Build 9 → 11) inkl. Codex-Runde `f9ca739`; 220+ Unit- + 9 UI-Tests grün.
