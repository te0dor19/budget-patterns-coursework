"""Verify actual derived evidence, deterministic clustering, and scope guard."""
import csv,json,sys,unittest
from pathlib import Path
import numpy as np
from scipy.spatial.distance import cdist
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src/clustering'))
import compare_algorithms as c
def read(p):
 with open(p,encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
class Tests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.o=Path(sys.argv[1]);cls.m=json.loads((cls.o/'manifest.json').read_text(encoding='utf-8'));cls.rows=read(cls.o/'candidates.csv');cls.parts=read(cls.o/'all_partitions.csv')
 def test_grid(self):
  self.assertEqual(len(self.rows),456);self.assertEqual(len({r['id'] for r in self.rows}),456)
  self.assertEqual(len(self.parts),456);self.assertEqual(self.m['repeats'],20)
 def test_partitions(self):
  for m,p in zip(self.rows,self.parts):
   self.assertEqual(m['id'],p['id']);labels=np.array([int(p[f'R{i:03}']) for i in range(1,86)])
   self.assertEqual(sum(labels==-1),int(m['noise']))
   self.assertEqual({str(k):int(sum(labels==k)) for k in sorted(set(labels)-{-1})},json.loads(m['sizes']))
 def test_baseline(self):
  for m in ['NC','NCF']:
   r=next(r for r in self.rows if r['model']==m and r['scaler']=='robust' and r['weights']=='features' and r['algorithm']=='Ward' and json.loads(r['params'])=={'k':3})
   self.assertEqual(list(json.loads(r['sizes']).values()),[72,8,5] if m=='NC' else [73,7,5])
 def test_gate(self):
  for model in self.m['chosen'].values():
   for role,r in model.items():
    self.assertGreaterEqual(r['clusters'],2);self.assertLessEqual(r['noise_pct'],10);self.assertGreaterEqual(r['ari_mean'],.6)
    self.assertGreaterEqual(r['bounded5'],68)
    if role=='granular':self.assertLessEqual(r['max_share'],.65)
 def test_peer_integrity(self):
  parts={r['id']:r for r in self.parts};pairs=read(self.o/'nearest_peers.csv');seen=set()
  for p in pairs:
   self.assertNotEqual(p['region_id'],p['peer_id']);self.assertNotIn('R033',(p['region_id'],p['peer_id']))
   self.assertLessEqual(float(p['common_distance']),self.m['radius']+1e-10)
   key=(p['id'],p['region_id'],p['peer_id']);self.assertNotIn(key,seen);seen.add(key)
   if p['id']!='GLOBAL-NC':
    labels=parts[p['id']];self.assertEqual(labels[p['region_id']],labels[p['peer_id']]);self.assertNotEqual(labels[p['region_id']],'-1')
 def test_pam(self):
  z=np.array([[0.,0.],[0,1],[1,0],[20,20],[20,21],[21,20]])
  a=c.pam(z,2);b=c.pam(z,2);np.testing.assert_equal(a,b);self.assertEqual(len(set(a)),2)
  self.assertEqual(len(set(a[:3])),1);self.assertEqual(len(set(a[3:])),1);self.assertNotEqual(a[0],a[3])
 def test_source_hash(self):
  self.assertEqual(c.sha(c.__file__),self.m['comparison_sha256'])
  self.assertEqual(c.sha(c.base.__file__),self.m['base_script_sha256'])
 def test_paired_global_lower_bound(self):
  r=read(self.o/'paired_distances.csv')
  self.assertTrue(all(not v['selected_over_global'] or float(v['selected_over_global'])>=1-1e-10 for v in r))
if __name__=='__main__':unittest.main(argv=[sys.argv[0]],verbosity=2)
