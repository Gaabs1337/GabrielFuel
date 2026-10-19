import csv
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from import_billa_products import parse_product


def page(*, protein="~11g", unit="100 Gramm"):
    return f'''<h1>nöm PRO Protein Skyr</h1>
    <table class="ws-product-detail-nutrition-table">
      <caption>Unzubereitet</caption><thead><tr><th>{unit}</th></tr></thead>
      <tbody>
        <tr><th scope="row">Energie</th><td>~58kcal<br>~245kJ</td></tr>
        <tr><th scope="row">Fett</th><td>~0,2g</td></tr>
        <tr><th scope="row">Kohlenhydrate</th><td>~3g</td></tr>
        <tr><th scope="row">davon Zucker</th><td>~3g</td></tr>
        <tr><th scope="row">Eiweiß</th><td>{protein}</td></tr>
        <tr><th scope="row">Salz</th><td>~0,1g</td></tr>
      </tbody>
    </table>'''


class BillaImportParserTests(unittest.TestCase):
    URL = "https://shop.billa.at/produkte/noem-pro-protein-skyr-00759817"

    def test_protein_with_eszett_is_read(self):
        row, source = parse_product(page(), self.URL)
        self.assertEqual(row["protein"], 11)
        self.assertEqual(source["nutritionPer100"]["protein"], 11)
        self.assertEqual(row["baseUnit"], "g")

    def test_less_than_is_unknown(self):
        row, source = parse_product(page(protein="&lt;0,5g"), self.URL)
        self.assertEqual(row["protein"], "")
        self.assertIsNone(source["nutritionPer100"]["protein"])

    def test_per_100_ml_stays_ml(self):
        row, _ = parse_product(page(unit="100 Milliliter"), self.URL)
        self.assertEqual(row["baseUnit"], "ml")
        self.assertEqual(row["defaultServingName"], "")
        self.assertEqual(row["defaultServingGrams"], "")

    def test_committed_batch_has_500_verified_products(self):
        root = Path(__file__).resolve().parents[2]
        batch = json.loads((root / "scripts/billa_import_batch_2026-10-03.json").read_text())
        manifest = json.loads((root / "scripts/food_catalog_sources.json").read_text())
        with (root / "scripts/brands_dach.csv").open(newline="") as stream:
            rows = {row["id"]: row for row in csv.DictReader(stream)}
        self.assertEqual(batch["count"], 500)
        self.assertEqual(len(batch["ids"]), 500)
        self.assertEqual(len(set(batch["ids"])), 500)
        for food_id in batch["ids"]:
            self.assertIn(food_id, rows)
            source = manifest["products"][food_id]
            self.assertEqual(source["status"], "verified")
            self.assertTrue(source["source"]["url"].startswith("https://shop.billa.at/produkte/"))
            self.assertEqual(rows[food_id]["name"], source["source"]["title"])


if __name__ == "__main__":
    unittest.main()
