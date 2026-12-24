import copy
from decimal import Decimal
import unittest
from unittest.mock import MagicMock

from contract import (ContractError, validate_runs, direction, fmt, summarize_totals,
                      validate_peers, lineage_keys, directional_agreement)
from db import Reader
import queries


def runs():
    params = {"k": 5, "radius_quantile": .9, "radius": 2.02, "threshold_pct": 15,
              "reference_model_id": 1, "baseline": "median", "base_year": 2021}
    return [dict(analysis_run_id=i, model_id=m, model_code=c, run_id=1,
                 method_version="two-level-v1", feature_spec_version="approved-two-level-v1",
                 base_year=2021, algorithm="K-means", code_commit="dmt",
                 model_commit="fit", environment_sha256="env", params_sha256="hash",
                 params=copy.deepcopy(params)) for i, m, c in [(3, 1, "NC"), (4, 2, "NCF")]]


def members():
    target = dict(region_id="target", year=2023, section_code="0100", metric_code="share",
                  analysis_run_id=3, run_id=1, baseline_count=5, decision="signal")
    peers = [dict(target, region_id=f"peer{i}", peer_rank=i, metric_status="computed",
                  metric_value=Decimal(i)) for i in range(1, 6)]
    return target, peers


class ContractTests(unittest.TestCase):
    def test_accepts_primary(self):
        self.assertEqual(validate_runs(runs())["NCF"]["analysis_run_id"], 4)

    def test_rejects_sensitivity(self):
        rows = runs()
        rows[1]["params"]["threshold_pct"] = 20
        with self.assertRaises(ContractError):
            validate_runs(rows)

    def test_rejects_wrong_pair(self):
        for key, value in [("run_id", 2), ("code_commit", "old"), ("params_sha256", "wrong"),
                           ("model_commit", "other"), ("environment_sha256", "other"),
                           ("model_code", "NC"), ("algorithm", "Ward")]:
            rows = runs()
            rows[1][key] = value
            with self.subTest(key=key), self.assertRaises(ContractError):
                validate_runs(rows)

    def test_missing_run(self):
        with self.assertRaises(ContractError):
            validate_runs(runs()[:1])

    def test_no_signal_not_zero_or_missing(self):
        self.assertEqual(direction({"decision": "no_signal", "relative_delta_pct": Decimal(3)}), "Нет сигнала")
        self.assertEqual(direction({"decision": "not_evaluable", "relative_delta_pct": None}), "Не оценивается")
        self.assertEqual(direction({"decision": "diagnostic", "relative_delta_pct": None}), "Диагностика")
        self.assertEqual(direction({"decision": "signal", "relative_delta_pct": -15}), "Ниже эталона")
        self.assertEqual(direction({"decision": "signal", "relative_delta_pct": 15}), "Выше эталона")
        self.assertNotEqual(fmt(None), fmt(0))

    def test_totals_coverage(self):
        rows = [dict(region_id="A", year=2023, executed_rub=Decimal("0")),
                dict(region_id="B", year=2023, executed_rub=None)]
        self.assertEqual(summarize_totals(rows), (Decimal(0), 1, 2))
        self.assertEqual(summarize_totals(rows[1:]), (None, 0, 1))
        with self.assertRaises(ContractError):
            summarize_totals(rows + rows)

    def test_actual_peers(self):
        target, peers = members()
        validate_peers(target, peers)
        with self.assertRaises(ContractError):
            validate_peers(target, peers[:4])
        validate_peers(dict(target, decision="not_evaluable", baseline_count=4), peers[:4])

    def test_reject_wrong_peer(self):
        for key, value in [("region_id", "target"), ("analysis_run_id", 4), ("year", 2024),
                           ("section_code", "0200"), ("metric_code", "nominal"), ("peer_rank", 8),
                           ("metric_value", None)]:
            target, peers = members()
            peers[0][key] = value
            with self.subTest(key=key), self.assertRaises(ContractError):
                validate_peers(target, peers)

    def test_lineage_keys(self):
        row = dict(section_code="0100", expense_ods_version_id=10, total_ods_version_id=11,
                   population_ods_version_id=None)
        self.assertEqual(list(lineage_keys(dict(row, metric_code="share")))[1][1:], ("TOTAL", 11))
        self.assertEqual(list(lineage_keys(dict(row, metric_code="per_capita")))[1][1:], (None, None))
        self.assertEqual(len(list(lineage_keys(dict(row, metric_code="nominal")))), 1)

    def test_queries_read_only_allowlist(self):
        for query in queries.ALLOWLIST:
            self.assertTrue(query.strip().startswith("SELECT"))
            self.assertNotIn(";", query)
        db = Reader(MagicMock())
        with self.assertRaises(ContractError):
            db.read("DELETE FROM dmt.signal_result")
        db.read(queries.SIGNALS, 3, 2024, "R033", "share")
        db.conn.cursor.return_value.__enter__.return_value.execute.assert_called_once_with(
            queries.SIGNALS, (3, 2024, "R033", "share"))

    def test_directional_agreement_joint_domain(self):
        def row(a, b, da=None, db=None):
            return dict(nc_decision=a, ncf_decision=b, nc_delta=da, ncf_delta=db)
        stats = directional_agreement([
            row("signal", "signal", 20, 25), row("signal", "signal", 20, -30),
            row("signal", "no_signal", 20, 0), row("no_signal", "signal", 0, -20),
            row("no_signal", "no_signal", 0, 0),
            row("signal", "not_evaluable", 20), row("diagnostic", "signal", None, 25),
        ])
        self.assertEqual(stats, dict(joint=5, same=1, opposite=1, nc_only=1,
                                    ncf_only=1, neither=1, union=4, jaccard=.25))
        self.assertIsNone(directional_agreement([row("no_signal", "no_signal")])["jaccard"])
        with self.assertRaises(ContractError):
            directional_agreement([row("signal", "signal", None, 20)])

    def test_total_and_signal_grain(self):
        self.assertIn("section_code='TOTAL'", queries.TOTALS)
        self.assertIn("NOT b.is_total", queries.SECTIONS)
        self.assertIn("analysis_run_id=%s", queries.SIGNALS)
        self.assertIn("p.signal_type='structural'", queries.PEERS)
        self.assertIn("ods_version_id=%s", queries.BUDGET_LINEAGE)


if __name__ == "__main__":
    unittest.main()

