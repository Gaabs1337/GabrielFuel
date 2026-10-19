"""Focused regression checks for the HOFER primary-source parser."""

from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from import_hofer_products import grams, parse_product


URL = "https://www.zurueckzumursprung.at/produkte/testprodukt/"


def page(properties: list[tuple[str, str]]) -> str:
    data = {"@graph": [{"@type": "Product", "name": "BIO-Testprodukt",
                        "brand": {"name": "Zurück zum Ursprung"}, "sku": "12345",
                        "url": URL,
                        "additionalProperty": [{"name": f"Nährwert pro Menge (100 g): {key} - Test",
                                                "value": value} for key, value in properties]}]}
    return '<script type="application/ld+json">' + json.dumps(data) + '</script>'


class HoferImportTests(unittest.TestCase):
    def test_threshold_is_unknown(self) -> None:
        self.assertIsNone(grams("< 0.5 g"))
        self.assertEqual(0.0, grams("0 g"))

    def test_explicit_per_100_values(self) -> None:
        source = page([("Brennwert", "1560 kJ / 370 kcal"),
                       ("Fett, davon gesättigte Fettsäuren", "5.9 g / 0.8 g"),
                       ("Kohlenhydrate, davon Zucker", "66 g / 15 g"),
                       ("Eiweiß", "10 g"), ("Salz", "0.03 g")])
        row, record = parse_product(source, URL, "2026-10-05")
        self.assertEqual((370.0, 5.9, 66.0, 15.0, 10.0),
                         (row["kcal"], row["fat"], row["carbs"], row["sugar"], row["protein"]))
        self.assertEqual("verified", record["status"])
        self.assertEqual("g", row["baseUnit"])

    def test_conflicting_supplier_values_are_rejected(self) -> None:
        source = page([("Brennwert", "1560 kJ / 370 kcal"),
                       ("Brennwert", "1400 kJ / 330 kcal"),
                       ("Fett", "5.9 g"), ("Kohlenhydrate", "66 g"),
                       ("Eiweiß", "10 g")])
        self.assertIsNone(parse_product(source, URL, "2026-10-05"))

    def test_missing_kcal_is_rejected(self) -> None:
        source = page([("Brennwert", "1560 kJ"), ("Fett", "5.9 g"),
                       ("Kohlenhydrate", "66 g"), ("Eiweiß", "10 g")])
        self.assertIsNone(parse_product(source, URL, "2026-10-05"))

    def test_staged_rows_match_source_snapshots(self) -> None:
        stage = Path(__file__).resolve().parents[1] / "import_staging_hofer.json"
        if not stage.exists():
            self.skipTest("staging file has not been created")
        data = json.loads(stage.read_text(encoding="utf-8"))
        self.assertEqual(data["accepted"], len(data["rows"]))
        self.assertEqual(data["accepted"], len(data["records"]))
        self.assertEqual(len({row["id"] for row in data["rows"]}), data["accepted"])
        for row in data["rows"]:
            record = data["records"][row["id"]]
            self.assertEqual("verified", record["status"])
            self.assertEqual("AT", record["market"])
            self.assertEqual(row["kcal"], record["nutritionPer100"]["kcal"])
            self.assertTrue(record["source"]["url"].startswith("https://www.zurueckzumursprung.at/produkte/"))


if __name__ == "__main__":
    unittest.main()
