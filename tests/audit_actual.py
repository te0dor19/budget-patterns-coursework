"""Independent CSV audit of DMT formulas on prepared artifacts; no DB writes."""
import csv,json,sys,zipfile,io,statistics,collections
from pathlib import Path
from decimal import Decimal as D
import numpy as np
from scipy.spatial.distance import cdist
def rows(p):
    with open(p,encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
mapping=rows(sys.argv[1]); tm={r['treasury_source_code'].zfill(2):r['region_id'] for r in mapping}; rm={r['rosstat_region']:r['region_id'] for r in mapping}
facts={(tm[r['treasury_code'].zfill(2)],int(r['year']),r['section_code']):r for r in rows(sys.argv[2])}
with zipfile.ZipFile(sys.argv[3]) as z: ros=list(csv.DictReader(io.StringIO(z.read('regional_panel_2021_2024.csv').decode('utf-8-sig'))))
pop={(rm[r['region']],int(r['year'])):D(r['population_annual_mean_thousand'])*1000 if r['population_annual_mean_thousand'] else None for r in ros}
def n(r,k):return D(r[k]) if r[k] else None
obs={}
for (r,y,s),f in facts.items():
    if s=='TOTAL':continue
    e=n(f,'executed_rub');t=n(facts[r,y,'TOTAL'],'executed_rub');p=pop[r,y];a=n(f,'approved_rub')
    obs[r,y,s,1]=e
    obs[r,y,s,2]=100*e/t if e is not None and t and t>0 else None
    obs[r,y,s,3]=e/p if e is not None and p and p>0 and r!='R033' else None
    obs[r,y,s,4]=None
    obs[r,y,s,5]=100*e/a if e is not None and a and a>0 else None
assert len(facts)==5100 and len(obs)==23800 and sum(v is None for (r,y,s,m),v in obs.items() if m==4)==4760
ids=sorted(r['region_id'] for r in mapping); idx={r:i for i,r in enumerate(ids)}
def mdl(code):return json.loads(Path(sys.argv[4],code+'_model.json').read_text())
def matrix(m):
    return np.array([[v['standardized'] for v in m['values'] if v['region_id']==r] for r in ids])
ref=mdl('NC'); common=cdist(matrix(ref),matrix(ref))
out=[]
for code in ['NC','NCF','NC_K6','NCF_PAM','NC_WARD','NCF_WARD']:
    m=mdl(code);native=cdist(matrix(m),matrix(m));cl={a['region_id']:a['cluster_no'] for a in m['assignments']}
    scenarios=[(5,'0.9',15)]
    if code in ('NC','NCF'):scenarios += [(k,q,t) for k,q,t in [(7,'0.9',15),(10,'0.9',15),(5,'0.8',15),(5,'0.95',15),(5,'0.9',5),(5,'0.9',10),(5,'0.9',20)]]
    for k,q,threshold in scenarios:
        radius=ref['config']['peer_radius'][q]; peers={r:sorted([p for p in ids if p!=r and p!='R033' and r!='R033' and cl[p]==cl[r] and common[idx[r],idx[p]]<=radius],key=lambda p:(native[idx[r],idx[p]],p)) for r in ids}
        counts=collections.Counter()
        for (r,y,s,metric),v in obs.items():
            pv=[obs[p,y,s,metric] for p in peers[r] if obs[p,y,s,metric] is not None][:k]
            assert len(pv)<=k
            counts['structural_refs']+=len(pv) if v is not None else 0
            b=statistics.median(pv) if len(pv)==k and v is not None else None
            prev=obs.get((r,y-1,s,metric)) if r!='R033' and v is not None else None
            for typ,base in [('structural',b),('temporal',prev)]:
                d='not_evaluable' if base is None else 'diagnostic' if base<=0 else 'signal' if abs(100*(v/base-1))>=threshold else 'no_signal'
                counts[typ+'_'+d]+=1
                if r=='R033' or metric==4:assert d=='not_evaluable'
        assert sum(counts[t+'_'+d] for d in ['signal','no_signal','not_evaluable','diagnostic'] for t in ['structural','temporal'])==47600
        out.append(dict(model=code,k=k,q=q,threshold=threshold,potential_targets=sum(len(p)>=k for p in peers.values()),**counts))
dest=Path(sys.argv[5]);dest.parent.mkdir(parents=True,exist_ok=True)
keys=sorted(set().union(*(r.keys() for r in out)))
with dest.open('w',encoding='utf-8',newline='') as f:
    w=csv.DictWriter(f,fieldnames=keys);w.writeheader();w.writerows(out)
print('PASS 5100 facts, 23800 observations, 47600 decisions per scenario;',len(out),'scenarios')
print('NULL by metric',dict(collections.Counter(m for (r,y,s,m),v in obs.items() if v is None)))
for r in out:
    if r['k']==5 and r['q']=='0.9' and r['threshold']==15:print(r)
