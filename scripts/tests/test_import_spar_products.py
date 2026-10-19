import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from import_spar_products import parse_number, parse_product


class SparImportTests(unittest.TestCase):
    def test_explicit_per_100_values_and_threshold(self):
        def field(value):
            return {"values": [{"valueString": value}]}

        data = {
            "productId": "2020001221899", "name1": "SPAR", "name2": "Mikrowellen Popcorn",
            "nutrition": {
                "preparationState": {"values": [{"nutritionGroup": 201, "valueString": "Unzubereitet"}]},
                "nutritionTable": {"201": {
                    "nutrientBasisQuantity": field("100,00 g"),
                    "energyKcal": field("ca. 447,00 kcal"),
                    "protein": field("ca. 8,00 g"),
                    "carbohydrates": field("ca. 42,00 g"),
                    "fat": field("ca. 25,00 g"),
                    "sugar": field("< 0,5 g"),
                }},
            },
        }
        parsed = parse_product(data, "https://www.spar.at/produktwelt/popcorn-p2020001221899")
        self.assertIsNotNone(parsed)
        row, record = parsed
        self.assertEqual(row["baseUnit"], "g")
        self.assertEqual(row["kcal"], 447)
        self.assertEqual(row["protein"], 8)
        self.assertEqual(row["sugar"], "")
        self.assertEqual(record["nutritionPer100"]["sugar"], None)

    def test_rejects_prepared_only_and_wrong_basis(self):
        self.assertIsNone(parse_number("<0,5 g", "g"))
        self.assertEqual(parse_number("ca. 0,7 g", "g"), 0.7)
        data = {
            "productId": "1234567", "name1": "SPAR", "name2": "Pasta",
            "nutrition": {
                "preparationState": {"values": [{"nutritionGroup": 1, "valueString": "Zubereitet"}]},
                "nutritionTable": {"1": {"nutrientBasisQuantity": {"values": [{"valueString": "100 g"}]}}},
            },
        }
        self.assertIsNone(parse_product(data, "https://www.spar.at/produktwelt/pasta-p1234567"))


if __name__ == "__main__":
    unittest.main()
