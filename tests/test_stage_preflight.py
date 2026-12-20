"""Offline regression tests on the actual input artifacts, no server required."""
import argparse
import copy
import csv
import hashlib
import io
import sys
import unittest
from pathlib import Path

sys.path.insert(0,str(Path(__file__).resolve().parents[1] / "src/load"))
import load_stage as loader

INPUTS = {}
class StagePreflightTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.blobs = {s: loader.read_input(p,s)[0] for s,p in INPUTS.items()}
        cls.rows = {s: loader.parse_csv(b,s) for s,b in cls.blobs.items()}

    def test_real_panels(self):
        for source, expected in (("treasury",5100),("rosstat",340)):
            self.assertEqual(loader.validate(self.rows[source],source)["rows"],expected)

    def test_null_counts(self):
        t = loader.validate(self.rows["treasury"],"treasury")["null_counts"]
        r = loader.validate(self.rows["rosstat"],"rosstat")["null_counts"]
        self.assertEqual((t["executed_rub"],t["approved_rub"],t["source_row"]),(320,96,3))
        self.assertEqual((r["population_annual_mean_thousand"],r["density_land_2021_person_km2"],r["cpi_annual_average_pct"]),(85,255,340))

    def test_wrong_header(self):
        for source, blob in self.blobs.items():
            broken = blob.replace(loader.SPECS[source][1][0].encode(), b"wrong",1)
            with self.assertRaises(ValueError):
                loader.parse_csv(broken,source)

    def test_duplicate_key(self):
        for source, original in self.rows.items():
            rows = copy.deepcopy(original)
            rows[-1] = rows[0].copy()
            with self.assertRaisesRegex(ValueError,"duplicate"):
                loader.validate(rows,source)

    def test_changed_total(self):
        rows = copy.deepcopy(self.rows["treasury"])
        total = next(r for r in rows if r["section_code"] == "TOTAL")
        total["executed_rub"] = str(loader.Decimal(total["executed_rub"])+1)
        with self.assertRaisesRegex(ValueError,"reconciliation"):
            loader.validate(rows,"treasury")

    def test_null_not_zero(self):
        rows = copy.deepcopy(self.rows["treasury"])
        blank = next(r for r in rows if r["execution_status"] == "blank")
        blank["executed_rub"] = "0"
        with self.assertRaisesRegex(ValueError,"Amount/status mismatch"):
            loader.validate(rows,"treasury")

    def test_rosstat_required_value(self):
        rows = copy.deepcopy(self.rows["rosstat"])
        rows[0]["grp_per_capita_rub"] = ""
        with self.assertRaisesRegex(ValueError,"required values absent"):
            loader.validate(rows,"rosstat")

    def test_wrong_report_date(self):
        rows = copy.deepcopy(self.rows["treasury"])
        rows[0]["source_report_date"] = "2021-01-01"
        with self.assertRaisesRegex(ValueError,"date mismatch"):
            loader.validate(rows,"treasury")

    def test_nonfinite(self):
        rows = copy.deepcopy(self.rows["rosstat"])
        rows[0]["grp_per_capita_rub"] = "NaN"
        with self.assertRaisesRegex(ValueError,"Nonfinite"):
            loader.validate(rows,"rosstat")

    def test_hash_same_zip_and_csv(self):
        import tempfile
        for source, blob in self.blobs.items():
            with tempfile.TemporaryDirectory() as d:
                p = Path(d)/loader.SPECS[source][0]
                p.write_bytes(blob)
                self.assertEqual(hashlib.sha256(loader.read_input(p,source)[0]).digest(),hashlib.sha256(blob).digest())

if __name__ == "__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--treasury",required=True,type=Path)
    p.add_argument("--rosstat",required=True,type=Path)
    args=p.parse_args()
    INPUTS.update(vars(args))
    unittest.main(argv=[sys.argv[0]],verbosity=2)
