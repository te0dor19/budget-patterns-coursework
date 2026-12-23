"""Regression against actual comparative partitions, repeat, missing and weights."""
import sys,csv,json,copy
from pathlib import Path
import numpy as np
from threadpoolctl import threadpool_limits
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src/clustering'))
import fit_approved as a
panel,cat=a.offline_panel(sys.argv[1],sys.argv[2])
with threadpool_limits(limits=1):
    ms=a.fit_all(panel,cat); repeat=a.fit_all(panel,cat)
    parts={r['id']:r for r in a.read_csv(sys.argv[3])}
    keys=['NC-robust-blocks-K-means-066','NCF-robust-features-K-means-237','NC-robust-blocks-K-means-069','NCF-zscore-features-K-medoids-359','NC-robust-features-Ward-001','NCF-robust-features-Ward-229']
    assert [a.digest(m) for m in ms]==[a.digest(m) for m in repeat]
    print('PASS 6 artifact repeat hashes')
    for m,key in zip(ms,keys):
        assert len(m['assignments'])==85
        assert all(r['cluster_no']==int(parts[key][r['region_id']]) for r in m['assignments'])
        for r in m['values']:
            f=m['features'][r['feature_no']-1]
            assert np.isclose(r['standardized'],(r['transformed']-f['center'])/f['scale']*f['weight'])
        print('PASS partition and coordinates',m['config']['model_code'])
    assert abs(ms[0]['config']['peer_radius']['0.9']-2.020303921111849)<1e-10
    print('PASS radius')
    p=copy.deepcopy(panel);p[0]['values']['urban_share_pct']=None
    m=a.fit_all(p,cat)[0]
    assert m['assignments'][0]['status']=='excluded'
    assert any(x['status']=='missing' for x in m['values'] if x['region_id']=='R001')
    print('PASS missing no imputation')
