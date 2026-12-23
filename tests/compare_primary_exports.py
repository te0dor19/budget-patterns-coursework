"""Exact categorical/rank comparisons to PR10; tolerant numeric comparison for
PostgreSQL numeric/percentile_cont vs Python Decimal/float. Standard library only.
python tests/compare_primary_exports.py primary_signals.csv primary_references.csv
"""
import csv,gzip,math,sys
from pathlib import Path
def read(p):
    op=gzip.open if str(p).endswith('.gz') else open
    with op(p,'rt',encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def key(x):return x['model'],x['region_id'],int(x['year']),x['section_code'].zfill(4),int(x['metric_id'])
def unique(rows,fn):
    d={fn(x):x for x in rows}
    if len(d)!=len(rows):raise AssertionError('Duplicate keys')
    return d
def close(a,b):
    nulls=('',None,'NULL')  # pgAdmin CSV may export SQL NULL as literal NULL
    if a in nulls or b in nulls:return a in nulls and b in nulls
    return math.isclose(float(a),float(b),rel_tol=1e-10,abs_tol=1e-9)
def main():
    if len(sys.argv)!=3:raise SystemExit(__doc__)
    d=Path(__file__).resolve().parents[1]/'docs/evidence/expected'
    want=read(d/'primary_joined.csv.gz');sig=unique(read(sys.argv[1]),lambda x:(*key(x),x['signal_type']))
    assert len(sig)==95200,len(sig)
    for x in want:
        for m in ('NC','NCF'):
            for typ in ('structural','temporal'):
                k=(m,x['region_id'],int(x['year']),x['section_code'].zfill(4),int(x['metric_id']),typ)
                obj=sig[k]
                assert obj['direction']==x[m+'_'+typ],(k,'direction',obj['direction'],x[m+'_'+typ])
                assert close(obj['relative_delta_pct'],x[m+'_'+typ+'_delta_pct']),(k,'delta')
                if typ=='structural':
                    assert int(obj['baseline_count'])==int(x[m+'_ref_count']),(k,'count')
                    assert close(obj['baseline_value'],x[m+'_baseline']),(k,'baseline')
    print('PASS 95200 signal states and relative deviations; structural counts and medians')
    exp=unique(read(d/'actual_reference_members.csv.gz'),lambda x:(*key(x),int(x['rank'])))
    got=unique(read(sys.argv[2]),lambda x:(*key(x),int(x['rank'])))
    assert got.keys()==exp.keys(),(len(got),len(exp))
    for k,x in exp.items():
        y=got[k]
        assert x['peer_id']==y['peer_id'],(k,'peer')
        assert close(x['native_distance'],y['native_distance']) and close(x['common_distance'],y['common_distance']),(k,'distance')
    print(f'PASS {len(got)} reference IDs, ranks, distances')
if __name__=='__main__':main()
