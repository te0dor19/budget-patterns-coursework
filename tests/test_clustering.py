"""Offline regression: test actual ready CSV, missing cases, stable labels, no imputation."""
import sys, unittest
from pathlib import Path
from unittest.mock import patch
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"src/clustering"))
import fit_regions as fit
class Contract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.panel,cls.cat=fit.offline_panel(*sys.argv[1:3])
        cls.models=fit.fit_both(cls.panel,cls.cat)
    def test_contract(self):
        fit.validate_memory(self.models,self.panel)
        for m in self.models:
            self.assertEqual(m["validation"]["assigned"],85)
            self.assertEqual(m["validation"]["selected"]["k"],3)
            self.assertEqual(len(fit.model_rows(m)["region_cluster"]),85)
        self.assertEqual([len(m["features"]) for m in self.models],[6,7])
        self.assertAlmostEqual(self.models[0]["validation"]["nc_ncf_ari"],0.9431198241,places=7)
    def test_reproducibility(self):
        repeat=fit.fit_both(self.panel,self.cat)
        self.assertEqual([fit.digest(m) for m in self.models],[fit.digest(m) for m in repeat])
    def test_missing_no_imputation(self):
        import copy
        panel=copy.deepcopy(self.panel); panel[0]["values"]["urban_share_pct"]=None
        with patch.object(fit,"REPEATS",3):
            m=fit.fit_both(panel,self.cat)
        fit.validate_memory(m,panel)
        for x in m:
            self.assertEqual(x["validation"]["assigned"],84)
            self.assertEqual(x["assignments"][0]["status"],"excluded")
            self.assertIsNone(x["assignments"][0]["cluster_no"])
            self.assertTrue(any(r["status"]=="missing" and r["region_id"]=="R001" for r in x["values"]))
    def test_zero_iqr_rejected(self):
        with self.assertRaises(ValueError): fit.scale(np.ones((10,2)))
    def test_invalid_scope_rejected(self):
        import copy
        p=copy.deepcopy(self.panel);p[32]["eligible"]=True
        with self.assertRaises(ValueError): fit.verify_panel(p)
    def test_scope_and_min_peers(self):
        for m in self.models:
            self.assertTrue(m["validation"]["selection_rule"].startswith("fallback"))
            self.assertEqual(m["validation"]["selected"]["min_eligible"],5)
            self.assertEqual([a for a in m["assignments"] if a["region_id"]=="R033"][0]["status"],"assigned")
    def test_input_hash_changes(self):
        import copy
        p=copy.deepcopy(self.panel);p[0]["values"]["urban_share_pct"]+=1
        with patch.object(fit,"REPEATS",3): m=fit.fit_both(p,self.cat)
        self.assertNotEqual(m[0]["config"]["input_sha256"],self.models[0]["config"]["input_sha256"])
    def test_feature_transform_domain(self):
        import copy
        p=copy.deepcopy(self.panel);p[0]["values"]["population_annual_mean_thousand"]=0
        with self.assertRaises(ValueError): fit.transformed(p,fit.FEATURES[:-1])
if __name__=="__main__":
    if len(sys.argv)!=3: raise SystemExit("test_clustering.py panel.csv|zip approved_ods_map.csv")
    unittest.main(argv=[sys.argv[0]],verbosity=2)
