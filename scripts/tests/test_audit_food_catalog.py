import importlib.util
import sys
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "audit_food_catalog.py"
SPEC = importlib.util.spec_from_file_location("audit_food_catalog", SCRIPT)
assert SPEC and SPEC.loader
audit = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = audit
SPEC.loader.exec_module(audit)


class FoodCatalogAuditTests(unittest.TestCase):
    def test_repository_catalog_has_no_mechanical_errors(self):
        report = audit.run_audit()
        self.assertEqual(report["summary"]["errors"], 0, report["findings"])
        self.assertEqual(report["summary"]["sourceCsvRows"], 1357)
        self.assertEqual(report["summary"]["curatedProductRows"], 1115)
        self.assertEqual(report["summary"]["bundledCatalogRows"], 5663)
        self.assertEqual(
            report["summary"]["provenanceCoverage"],
            {"unverified": 63, "verified": 1050, "needs_recheck": 2},
        )
        self.assertEqual(report["summary"]["nutritionSnapshots"], 996)

    def test_strict_mode_exposes_remaining_primary_source_debt(self):
        report = audit.run_audit(require_primary_sources=True)
        self.assertGreater(report["summary"]["errors"], 0)
        self.assertIn("primary_source_required", report["summary"]["findingCodes"])

    def test_match_key_regressions(self):
        self.assertEqual(audit.match_key("Äpfel"), "apfel")
        self.assertEqual(audit.match_key("Bananen"), "banan")
        self.assertEqual(audit.match_key("Wiener Würstchen"), "wiener wuerstch")
        self.assertEqual(audit.normalize_name("Topfen"), "quark")
        self.assertEqual(audit.normalize_name("Marillen"), "aprikose")

    def test_number_parser_rejects_nonfinite_and_malformed_values(self):
        self.assertIsNone(audit.parse_number("not-a-number"))
        self.assertIsNone(audit.parse_number("NaN"))
        self.assertIsNone(audit.parse_number("Infinity"))
        self.assertEqual(audit.parse_number("12,5"), 12.5)

    def test_source_nutrition_snapshot_detects_csv_drift(self):
        row = {
            "id": "fixture-product",
            "kcal": "100",
            "protein": "10",
            "carbs": "12",
            "fat": "2",
            "sugar": "3",
            "fiber": "1",
            "salt": "0.2",
            "_source_file": "brands_dach.csv",
            "_line": 2,
        }
        manifest = {
            "defaults": {},
            "products": {
                "fixture-product": {
                    "status": "verified",
                    "checkedAt": "2026-08-29",
                    "source": {"url": "https://manufacturer.example/product"},
                    "evidence": "Fixture label",
                    "nutritionPer100": {
                        "kcal": 101,
                        "protein": 10,
                        "carbs": 12,
                        "fat": 2,
                        "sugar": 3,
                        "fiber": 1,
                        "salt": 0.2,
                    },
                }
            },
        }
        findings = []
        coverage, snapshot_count = audit.validate_manifest(
            [row], manifest, findings, require_primary_sources=False,
        )
        self.assertEqual(coverage, {"verified": 1})
        self.assertEqual(snapshot_count, 1)
        self.assertEqual(
            [finding.code for finding in findings],
            ["provenance_value_drift"],
        )


if __name__ == "__main__":
    unittest.main()
