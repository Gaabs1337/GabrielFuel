"""Checks for the official Lidl AT staging parser and committed batch."""

import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

from import_lidl_products import parse  # noqa: E402


class LidlImportTests(unittest.TestCase):
    def test_parse_exact_per_100_values(self):
        page = """<title>Zimtschnecke 102 g | Lidl</title>
        <p><strong>Nährwerte (pro 100 g)</strong></p><ul>
        <li>Energie (kJ/kcal): 1703/407</li><li>Fett (g): 19</li>
        <li>Kohlenhydrate (g): 50</li><li>davon Zucker (g): 20</li>
        <li>Eiwei&szlig; (g): 6,7</li><li>Salz (g): 0,85</li></ul>"""
        row, record = parse(page, "https://www.lidl.at/p/zimtschnecke-102-g/p10040982")
        self.assertEqual(row["id"], "br-lidl-10040982")
        self.assertEqual((row["kcal"], row["protein"], row["baseUnit"]), (407, 6.7, "g"))
        self.assertEqual(record["nutritionPer100"]["salt"], 0.85)

    def test_missing_or_conflicting_values_rejected(self):
        page = """<title>Test | Lidl</title><strong>Nährwerte (pro 100 g)</strong>
        <ul><li>Energie (kJ/kcal): 400/100</li><li>Fett (g): 1</li>
        <li>Kohlenhydrate (g): 2</li><li>Eiweiß (g): 3</li></ul>"""
        url = "https://www.lidl.at/p/test/p12345"
        self.assertIsNotNone(parse(page, url))
        self.assertIsNone(parse(page.replace("Eiweiß (g): 3", "Eiweiß (g): <3"), url))
        self.assertIsNone(parse(page + page.replace("400/100", "800/200"), url))

    def test_staging_matches_verified_source_snapshots(self):
        staged = json.loads((ROOT / "scripts/import_staging_lidl.json").read_text())
        batch = json.loads((ROOT / "scripts/lidl_import_batch_2026-10-05.json").read_text())
        rows, products = staged["rows"], staged["products"]
        self.assertEqual(len(rows), 47)
        self.assertEqual(len(rows), len(products))
        self.assertEqual(batch["ids"], [row["id"] for row in rows])
        self.assertEqual(staged["candidatePages"], 675)
        self.assertEqual(staged["fetchErrors"], [])
        for row in rows:
            record = products[row["id"]]
            self.assertEqual(record["status"], "verified")
            self.assertTrue(record["source"]["url"].startswith("https://www.lidl.at/p/"))
            self.assertEqual(row["kcal"], record["nutritionPer100"]["kcal"])
            self.assertGreaterEqual(row["protein"], 0)
            self.assertGreaterEqual(row["carbs"], 0)
            self.assertGreaterEqual(row["fat"], 0)


if __name__ == "__main__":
    unittest.main()
