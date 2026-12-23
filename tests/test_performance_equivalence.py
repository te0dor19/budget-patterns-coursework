"""Offline relational regression: SQLite executes the old and scoped joins on prepared
2021-24 inputs. This does NOT benchmark or certify PostgreSQL or its numeric engine.
Usage: python tests/test_performance_equivalence.py --root PATH_TO_PRIOR_WORKSPACE
"""
import argparse,csv,gzip,io,json,sqlite3,statistics,time,zipfile
from decimal import Decimal as D
from pathlib import Path
import numpy as np
from scipy.spatial.distance import cdist
def rows(p):
    with open(p,encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def zipped(p):
    with gzip.open(p,'rt',encoding='utf-8') as f:return list(csv.DictReader(f))
def main():
    pa=argparse.ArgumentParser();pa.add_argument('--root',required=True);a=pa.parse_args();r=Path(a.root)
    mp=rows(r/'ods_impl/docs/evidence/ods_region_map.csv');ids=sorted(x['region_id'] for x in mp);ix={x:i for i,x in enumerate(ids)}
    tm={x['treasury_source_code'].zfill(2):x['region_id'] for x in mp};rm={x['rosstat_region']:x['region_id'] for x in mp}
    facts={(tm[x['treasury_code'].zfill(2)],int(x['year']),x['section_code']):x for x in rows(r/'treasury_full/treasury_expenses.csv')}
    with zipfile.ZipFile(r/'project_sources/09-rosstat_data_check_2021_2024.zip') as z:ros=list(csv.DictReader(io.StringIO(z.read('regional_panel_2021_2024.csv').decode('utf-8-sig'))))
    pop={(rm[x['region']],int(x['year'])):D(x['population_annual_mean_thousand'])*1000 if x['population_annual_mean_thousand'] else None for x in ros}
    def n(x,k):return D(x[k]) if x[k] else None
    obs={}
    for (reg,y,s),f in facts.items():
        if s=='TOTAL':continue
        e=n(f,'executed_rub');t=n(facts[reg,y,'TOTAL'],'executed_rub');p=pop[reg,y];v=n(f,'approved_rub')
        obs.update({(reg,y,s,1):e,(reg,y,s,2):100*e/t if e is not None and t and t>0 else None,(reg,y,s,3):e/p if e is not None and p and p>0 and reg!='R033' else None,(reg,y,s,4):None,(reg,y,s,5):100*e/v if e is not None and v and v>0 else None})
    keys=sorted(obs);assert len(keys)==23800
    refdir=r/'val_impl/docs/evidence/validation'; prior=zipped(refdir/'actual_reference_members.csv.gz'); joined=zipped(refdir/'primary_joined.csv.gz')
    expected={(x['region_id'],int(x['year']),x['section_code'],int(x['metric_id'])):x for x in joined}
    db=sqlite3.connect(':memory:');db.executescript('''
    CREATE TABLE obs(run INTEGER,id INTEGER PRIMARY KEY,region TEXT,year INTEGER,section TEXT,metric INTEGER,value TEXT);
    CREATE UNIQUE INDEX obs_grain ON obs(run,region,year,section,metric);
    CREATE TABLE scope(run INTEGER,region TEXT,year INTEGER,allowed INTEGER,PRIMARY KEY(run,region,year));
    CREATE TABLE pairs(target TEXT,peer TEXT,dist REAL,common_dist REAL,PRIMARY KEY(target,peer));''')
    # Include a distracting historical run, same grain with independent IDs.
    db.executemany('INSERT INTO obs VALUES (?,?,?,?,?,?,?)',[(run,i+run*100000,*key,str(obs[key]) if obs[key] is not None else None) for run in (1,2) for i,key in enumerate(keys)])
    db.executemany('INSERT INTO scope VALUES (?,?,?,?)',[(run,reg,y,int(reg!='R033')) for run in (1,2) for reg in ids for y in range(2021,2025)])
    db.executescript('CREATE TEMP TABLE scoped_obs AS SELECT * FROM obs WHERE run=1; CREATE UNIQUE INDEX tmp_grain ON scoped_obs(region,year,section,metric); CREATE TEMP TABLE scoped_scope AS SELECT * FROM scope WHERE run=1; CREATE UNIQUE INDEX tmp_scope ON scoped_scope(region,year); ANALYZE;')
    modeldir=r/'approved_impl/docs/evidence/approved'
    def model(code):
        m=json.loads((modeldir/(code+'_model.json')).read_text());z={(x['region_id'],x['feature_no']):x['standardized'] for x in m['values']}
        return m,np.array([[z[reg,f['feature_no']] for f in m['features']] for reg in ids]),{x['region_id']:x['cluster_no'] for x in m['assignments']}
    nc,z,c=model('NC');common=cdist(z,z);radius=nc['config']['peer_radius']['0.9']
    for code in ('NC','NCF'):
        m,z,c=model(code);native=cdist(z,z)
        db.execute('DELETE FROM pairs')
        db.executemany('INSERT INTO pairs VALUES(?,?,?,?)',[(x,y,float(native[ix[x],ix[y]]),float(common[ix[x],ix[y]])) for x in ids for y in ids if x!=y and c[x]==c[y] and common[ix[x],ix[y]]<=radius])
        def query(o,g):return f'''SELECT * FROM (
        SELECT o.id,b.id,row_number() over(partition by o.id order by p.dist,b.region COLLATE binary) rank,
        p.dist,p.common_dist,b.value FROM {o} o JOIN pairs p ON p.target=o.region
        JOIN {o} b ON b.run=o.run AND b.region=p.peer AND (b.year,b.section,b.metric)=(o.year,o.section,o.metric)
        JOIN {g} g ON g.run=o.run AND (g.region,g.year)=(o.region,o.year)
        JOIN {g} h ON h.run=o.run AND (h.region,h.year)=(b.region,b.year)
        WHERE o.run=1 AND o.value IS NOT NULL AND b.value IS NOT NULL AND g.allowed=1 AND h.allowed=1)
        WHERE rank<=5 ORDER BY 1,3'''
        old=db.execute(query('obs','scope')).fetchall()
        # Scoped version has same grain and sort; scope run constant retained in this harness.
        new=db.execute(query('scoped_obs','scoped_scope')).fetchall()
        assert old==new,code
        actual=[(keys[x-100000],keys[y-100000][0],rank) for x,y,rank,*_ in new]
        want=[((x['region_id'],int(x['year']),x['section_code'],int(x['metric_id'])),x['peer_id'],int(x['rank'])) for x in prior if x['model']==code]
        assert sorted(actual)==sorted(want),code
        refs={}
        for x,y,rank,dist,com,val in new:refs.setdefault(keys[x-100000],[]).append(D(val))
        def decide(v,b):
            if v is None or b is None:return 'not_evaluable'
            if b<=0:return 'diagnostic'
            rel=100*(v/b-1)
            return 'above' if rel>=15 else 'below' if rel<=-15 else 'no_signal'
        from collections import Counter
        cs=Counter();ct=Counter()
        for k in keys:
            v=obs[k];ps=refs.get(k,[]);b=statistics.median(ps) if len(ps)==5 else None
            s=decide(v,b);t=decide(v,obs.get((k[0],k[1]-1,k[2],k[3])) if k[0]!='R033' else None)
            assert s==expected[k][code+'_structural'] and t==expected[k][code+'_temporal'],(code,k,s,t)
            cs[s]+=1;ct[t]+=1
        print(f'PASS {code}: {len(new)} exact ordered reference rows; 23800 structural and 23800 temporal decisions match PR10; signals {cs["above"]+cs["below"]}/{ct["above"]+ct["below"]}',flush=True)
        print('SQLite scoped query plan (not a PostgreSQL plan):',flush=True)
        for entry in db.execute('EXPLAIN QUERY PLAN '+query('scoped_obs','scoped_scope')):print(entry)
    print('PASS cross-run isolation, scope guard, ranks, NULLs and decisions; PostgreSQL execution NOT tested.')
if __name__=='__main__':main()
