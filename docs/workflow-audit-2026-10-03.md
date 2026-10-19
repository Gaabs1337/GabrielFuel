# Workflow-Audit — 3. Oktober 2026

## Maßstab

„10/10“ bedeutet hier: Der Weg ist auffindbar, benötigt wenige Schritte, zeigt vor dem Schreiben klar an, was geloggt wird, schreibt zuverlässig genau einmal, erlaubt Korrektur oder Rückgängig, funktioniert ohne HealthKit und behandelt Offline- und Fehlerfälle verständlich. Ein erfolgreicher Simulatorlauf belegt noch keine 10/10-Nutzererfahrung; echte Geräte, Kamera, Widget und HealthKit müssen zusätzlich geprüft werden.

## Stand der Workflows

| Workflow | Befund und umgesetzte Änderung | Noch zu prüfen |
| --- | --- | --- |
| Onboarding und Zielsetzung | Ziel, Gewicht, Aktivität und optionaler Health-Zugriff sind geführt; frühere Korrekturen für den adaptiven Einstieg liegen im Arbeitsstand. | Erster Start und Wiederaufnahme nach Abbruch am Gerät. |
| Tagesübersicht und Datum | Tageswechsel, leere Tage, Mahlzeiten-Slots, Wiederholung und Kopieren vorhanden. Kopieren eines ganzen Slots/Tages schreibt jetzt eine gemeinsame Transaktion und meldet Fehlschläge. | Gesten und Safe-Area auf kleinen iPhones; Zeitzonenwechsel. |
| Einzelnes Lebensmittel suchen/loggen | Lokale Daten, Verlauf/Favoriten, OpenFoodFacts und Mengenwahl vorhanden. Lokale Treffer werden vor der Begrenzung gerankt; gleichnamige Markenprodukte bleiben getrennt. Der Lebensmittel-Editor hält Änderungen lokal bis „Fertig“ und prüft die Nährwerte. | Reale Suchgeschwindigkeit und Trefferqualität bei mehreren Schreibweisen. |
| Mehrere Lebensmittel auf einmal | Auswahlkorb, Mengenänderung, Entfernen, Mahlzeitenwechsel, ein gemeinsamer Commit und Rückgängig. Rezepte können jetzt ebenfalls in die Auswahl; ein Scan zeigt korrekt „zur Auswahl hinzugefügt“. Ein Save-Fehler lässt die Auswahl erhalten. | Mehrfachscan, Sheet-Gesten und VoiceOver am Gerät. |
| Barcode und Offline | Bundled GTINs werden vor dem Netzlookup aufgelöst; gescannte dm-Produkte funktionieren damit offline. | Kamera-Berechtigung, UPC/EAN-Varianten und Scanner-Performance auf Geräten. |
| Rezepte und wiederkehrende Mahlzeiten | Rezepte sind im Mehrfachauswahl-Flow vorbereitet und ihre Portion kann vor dem Commit geändert werden. Letzte Verwendung wird erst beim erfolgreichen Schreiben aktualisiert. | Erstellung, Änderung und Löschen mit älteren gespeicherten Rezepten. |
| Eintrag bearbeiten/löschen | Editieren und Löschen sichern zuerst lokal; HealthKit wird danach angepasst. Fehler werden angezeigt, das Sheet bleibt offen. Undo löscht Health-Samples erst nach erfolgreichem lokalen Save. | HealthKit-Berechtigung und Sync-Fehler am Gerät. |
| Wasser und Widget | Wasser im Sheet speichert sofort oder zeigt Fehler; bei vergangenen Tagen nennt die Ansicht jetzt das ausgewählte Datum. Die Widget-Outbox wird erst nach SwiftData-Save geleert; neu eintreffende Taps bleiben erhalten. | Widget-Taps bei App-Start, Hintergrundwechsel und sehr schnellem mehrfachen Tippen. |
| Gewicht | Tages-Upsert, Bereichsgrenzen und Trendansicht vorhanden. Sheet und Home-Stepper speichern vor HealthKit; Stats-Stepper speichert auch bei abgeschaltetem HealthKit. Fehler werden gezeigt. | Sync mit externen Waagen und Konflikte nach erneutem Health-Import. |
| Training | Health-Import, Überlappungs-Deduplizierung und manueller Eintrag vorhanden. | Echte Health-Workout-Quellen und Berechtigungswechsel. |
| Adaptive Empfehlung | Datendeckung, Konfidenzgrenzen, Vorschlag, Skip/Edit und Zielerreichung vorhanden. | Längere Realhistorien und Randfälle mit lückenhaftem Tracking. |
| Statistiken und Einstellungen | Zeitraum, Trends, Detailansichten, Ziel- und Notification-Einstellungen vorhanden. | Lesbarkeit/Dynamic Type, Export/Import und Rückkehr aus Systemberechtigungen. |

## Gefundene Fehler und Korrekturen

1. Gleichnamige Produkte konnten in der Suche zusammenfallen: Deduplizierung nutzt jetzt Produkt-ID und Barcode.
2. Die lokale Suche schnitt Ergebnisse vor dem Ranking ab: erst ranken, dann begrenzen.
3. Der Scan meldete „geloggt“, obwohl nur ausgewählt war: Wortlaut korrigiert.
4. Rezepte waren im Mehrfachauswahl-Flow nicht nutzbar: Rezeptentwürfe und Mengenänderung ergänzt.
5. Die Widget-Wasser-Outbox konnte vor erfolgreichem Save verloren gehen: Save vor Entfernen, neue Taps erhalten.
6. Ein fehlgeschlagener Food-Save konnte trotzdem HealthKit anstoßen: lokale Speicherung ist Voraussetzung.
7. Gewicht, Wasser und Edit/Löschen konnten einen Save-Fehler verschweigen: Fehleranzeige und kein Erfolgssignal/Health-Mirror bei Fehlschlag.
8. Das Kopieren eines Tages konnte nur teilweise gelingen: alle kopierten Lebensmittel werden als Batch geschrieben.
9. Der Stats-Gewichts-Stepper war bei ausgeschaltetem HealthKit vom SwiftData-Save abgeschnitten: lokale Speicherung erfolgt unabhängig vom Sync-Schalter.
10. Eine Zielumstellung konnte nach fehlgeschlagenem Speichern als abgeschlossen erscheinen: der Dialog bleibt nun offen und zeigt den Fehler.
11. Wasser auf einem historischen Tag war als „Heute“ beschriftet: die Ansicht zeigt das gewählte Datum.
12. Das Bearbeiten eines Lebensmittels schrieb schon beim Tippen direkt in SwiftData: Eingaben bleiben nun lokal bis „Fertig“; Speichern und Löschen haben eine Fehlerbehandlung.
13. Die Rezeptverwaltung schloss nach „Speichern“ ohne bestätigten SwiftData-Save: der Builder bleibt bei einem Fehler offen.
14. Beim Anlegen eigener Lebensmittel konnten negative kcal, ungültige Makros oder ein fehlgeschlagener Save unbemerkt durchgehen: Werte werden validiert und vor dem Öffnen der Mengenwahl gespeichert.
15. Ein Rückgängig während eines laufenden HealthKit-Schreibvorgangs konnte nachträglich Health-Samples hinterlassen: Nach dem Schreiben wird die lokale Existenz erneut geprüft; bei bereits gelöschtem Eintrag werden die Samples entfernt.
16. Ein älterer Skyr-Eintrag setzte „<0,5 g Fett“ als exakt 0,5 g an: Der unbekannte exakte Wert bleibt nun leer und ist mit der Nährwertquelle dokumentiert.

## Katalog

Der gebündelte Katalog enthält 5.454 Einträge. Davon sind 859 kuratierte Marken-/Fast-Food-Produkte; 723 haben eine dokumentierte Primärquelle, 134 noch keine und zwei müssen erneut geprüft werden. In diesen Schritten kamen 658 quellengeprüfte Produkte von SPAR, BILLA, Lidl und dm hinzu, darunter Eigenmarken und proteinreiche DACH-Produkte. Die neueste Runde fügte genau 500 Produkte anhand offizieller BILLA-Produktseiten hinzu: 160 Clever, 160 BILLA, 75 Ja! Natürlich, 35 Vegavita, 30 nöm und 40 weitere Sport-/Proteinprodukte. Die IDs stehen in `scripts/billa_import_batch_2026-10-03.json`. Nährwerte mit bloßen Grenzangaben wie „<0,5 g“ bleiben unbekannt; aus BILLA-Artikelnummern werden keine Barcodes erfunden. Für geeignete andere Einträge sind geprüfte GTINs im Bundle hinterlegt. CSV, Quellenmanifest, Importskript und reproduzierbarer Build liegen unter `scripts/`; der Auditbericht unter `docs/audits/`.

**Datenrisiken:** Die 134 unbestätigten kuratierten Produkte sind Bestandsdaten. Werte können sich durch Rezepturänderungen ändern. Vor einer Aussage über vollständige Supermarktabdeckung fehlen weitere geprüfte Artikel von HOFER, Penny und mehr BILLA-/Lidl-Sortiment. Österreichische Suchbegriffe/Synonyme wurden bewusst nicht erweitert.

## Verifikation und Freigabegrenze

Die Xcode-Lizenz ist akzeptiert. Der generische iOS-Build, der iPhone-17-Simulator-Build und der aktuelle iOS-Release-Build einschließlich Widget liefen erfolgreich; dabei wurde ein optionaler Rückgabewert in `FoodLogger.repeatLog` korrigiert. Die App wurde im iPhone-17-Simulator installiert und gestartet. Der vollständige Xcode-Lauf nach den letzten Code- und Katalogänderungen bestand 271 von 271 Tests ohne Fehler oder Skip. Darin enthalten ist ein UI-Test für zwei Lebensmittel in einer Auswahl, einen gemeinsamen Commit und Rückgängig. Der Such-UI-Test wurde nach der 500-Produkt-Erweiterung auf konkrete Produktabfragen aktualisiert und prüft nun auch einen neuen Vegavita-Eintrag. Der Python-Katalog-Self-Test und alle neun Skript-Regressionstests bestanden; der Katalog-Audit hat null mechanische Fehler. `devicectl` fand kein physisches iPhone. Die Geräteprüfung für Kamera, Widget und HealthKit sowie eine ehrliche 10/10-Abnahme fehlen weiterhin.

## Nächste Schritte

1. Multi-Food-Tracking, Suche, Barcode, Rezept, Tageskopie, Undo, Wasser, Gewicht und Speichern bei Fehlern manuell durchgehen. HealthKit-Synchronisierung, Kamera und Widget-Wasser auf einem echten iPhone prüfen; ein Simulator kann diese Geräteintegration nicht vollständig abnehmen.
3. Den Produktkatalog nach Einkaufsrelevanz erweitern: zuerst häufig getrackte Produkte und Eigenmarken bei BILLA, SPAR, Lidl, dm, HOFER und Penny; dann weitere DACH-Proteinprodukte, Fertiggerichte, Getränke und Snacks. Nur belegte 100-g-Nährwerte übernehmen und GTINs nur bei einer verifizierten Quelle eintragen.
4. Die 134 bestehenden Produkte ohne Primärquelle und zwei Wiedervorlagen abarbeiten. Rezepturänderungen und doppelte Suchtreffer regelmäßig mit dem Katalog-Audit prüfen. Österreichische Synonyme bleiben nach Nutzerwunsch vorerst zurückgestellt.
