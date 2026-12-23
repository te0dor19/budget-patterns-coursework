"""SQLite execution of rewritten relational queries on saved PR10 fixtures.
Usage: python tests/test_validation_equivalence.py --workspace PATH
PG-specific GROUPING SETS/percentile/numeric syntax is adapted; no PG benchmark.
"""
import argparse, sqlite3, re, json
from pathlib import Path
import numpy as np
import pandas as pd
pa=argparse.ArgumentParser();pa.add_argument('--workspace',type=Path);pa.add_argument('--expected',type=Path);pa.add_argument('--models',type=Path);a=pa.parse_args()
base=a.expected or (a.workspace/'val_impl/docs/evidence/validation')
models=a.models or (a.workspace/'approved_impl/docs/evidence/approved')
folder=Path(__file__).resolve().parents[1]/'sql/validation/queries'
d=pd.read_csv(base/'primary_joined.csv.gz')
db=sqlite3.connect(':memory:')
db.create_function('greatest',2,lambda a,b:max([v for v in (a,b) if v is not None],default=None))
for name,q in [('q25',.25),('q50',.5),('q75',.75)]:
    def factory(q=q):
        class Quant:
            def __init__(self):self.v=[]
            def step(self,x):
                if x is not None:self.v.append(x)
            def finalize(self):return float(np.quantile(self.v,q)) if self.v else None
        return Quant
    db.create_aggregate(name,1,factory())
db.executescript("""ATTACH DATABASE ':memory:' AS dmt; ATTACH DATABASE ':memory:' AS dds;
CREATE TABLE dmt.analysis_run(analysis_run_id INTEGER PRIMARY KEY,model_id INTEGER,params TEXT,status TEXT,method_version TEXT,code_commit TEXT);
CREATE TABLE dds.clustering_model(model_id INTEGER PRIMARY KEY,model_code TEXT,run_id INT);
CREATE TABLE dmt.metric_observation(observation_id INTEGER PRIMARY KEY,analysis_run_id INTEGER,region_id TEXT,year INT,budget_type_id INT,section_code INT,metric_id INT);
CREATE UNIQUE INDEX dmt.obsgrain ON metric_observation(analysis_run_id,region_id,year,budget_type_id,section_code,metric_id);
CREATE TABLE dmt.signal_result(observation_id INTEGER,signal_type TEXT,decision TEXT,relative_delta_pct REAL,baseline_count INTEGER,PRIMARY KEY(observation_id,signal_type));
CREATE TABLE dmt.dim_metric(metric_id INTEGER PRIMARY KEY,metric_code TEXT);
CREATE TABLE dmt.signal_reference_member(observation_id INTEGER,signal_type TEXT,reference_distance REAL);
CREATE INDEX dmt.refidx ON signal_reference_member(observation_id,signal_type);
CREATE TABLE dds.model_feature_value(model_id INT,region_id TEXT,feature_no INT,standardized_value REAL,transformed_value REAL,value_status TEXT);
CREATE TABLE dds.model_feature(model_id INT,feature_no INT,transform_code TEXT);
CREATE TABLE dds.region_cluster(model_id INT,region_id TEXT,cluster_no INT);
""")
params=json.dumps(dict(k=5,radius_quantile=.9,threshold_pct=15,reference_model_id=1))
obs=[];sigs=[];keys={}
for offset,(run,model) in enumerate([(3,'NC'),(4,'NCF')]):
    db.execute('INSERT INTO dmt.analysis_run VALUES(?,?,?,?,?,?)',(run,offset+1,params,'success','v1','current'))
    db.execute('INSERT INTO dds.clustering_model VALUES(?,?,1)',(offset+1,model))
    for i,row in enumerate(d.itertuples()):
        oid=offset*len(d)+i+1
        obs.append((oid,run,row.region_id,row.year,1,row.section_code,row.metric_id))
        keys[model,row.region_id,row.year,row.section_code,row.metric_id]=oid
        for typ in ('structural','temporal'):
            state=getattr(row,model+'_'+typ);delta=getattr(row,model+'_'+typ+'_delta_pct')
            sigs.append((oid,typ,'signal' if state in ('above','below') else state, None if pd.isna(delta) else delta, getattr(row,model+'_ref_count') if typ=='structural' else 0))
db.executemany('INSERT INTO dmt.metric_observation VALUES(?,?,?,?,?,?,?)',obs)
db.executemany('INSERT INTO dmt.signal_result VALUES(?,?,?,?,?)',sigs)
db.executemany('INSERT INTO dmt.dim_metric VALUES(?,?)',d[['metric_id','metric']].drop_duplicates().itertuples(index=False,name=None))
refs=pd.read_csv(base/'actual_reference_members.csv.gz')
db.executemany('INSERT INTO dmt.signal_reference_member VALUES(?,?,?)',((keys[r.model,r.region_id,r.year,r.section_code,r.metric_id],'structural',r.common_distance) for r in refs.itertuples()))
for model_id,model in [(1,'NC'),(2,'NCF')]:
    m=json.loads((models/f'{model}_model.json').read_text())
    db.executemany('INSERT INTO dds.model_feature_value VALUES(?,?,?,?,?,?)',((model_id,r['region_id'],r['feature_no'],r['standardized'],r['transformed'],'observed') for r in m['values']))
    db.executemany('INSERT INTO dds.model_feature VALUES(?,?,?)',((model_id,r['feature_no'],r['transform']) for r in m['features']))
    db.executemany('INSERT INTO dds.region_cluster VALUES(?,?,?)',((model_id,r['region_id'],r['cluster_no']) for r in m['assignments']))
def query(n):
    sql=next(folder.glob(f'{n:02d}_*.sql')).read_text()
    sql=sql.split("RAISE NOTICE 'START "+next(folder.glob(f'{n:02d}_*.sql')).stem[3:]+"';\nEND $$;\n")[1].split('\nDO $$ BEGIN')[0]
    for k,v in [('nc_id',3),('ncf_id',4)]:sql=sql.replace(f"current_setting('budget_validation.{k}')::bigint",str(v))
    sql=sql.replace('::numeric','*1.0')
    return re.sub(r'percentile_cont\((\.25|\.5|\.75)\) WITHIN GROUP\(ORDER BY (\w+)\)',lambda m:{'.25':'q25','.5':'q50','.75':'q75'}[m[1]]+'('+m[2]+')',sql)
def compare(actual,expected,keys,values):
    x=actual.sort_values(keys).reset_index(drop=True)[keys+values]
    y=expected.sort_values(keys).reset_index(drop=True)[keys+values]
    pd.testing.assert_frame_equal(x,y,check_dtype=False,rtol=1e-10,atol=1e-9)
# Grouping sets emulated as three actual SELECTs in SQLite, with absent dimensions NULL.
q=query(1)
e=pd.read_csv(base/'nc_ncf_agreement.csv').rename(columns={'type':'signal_type','metric':'metric_code'})
for grain,group,cols in [('all','signal_type',['signal_type']),('metric','signal_type,metric_code',['signal_type','metric_code']),('section_code+year+metric','signal_type,section_code,year,metric_code',['signal_type','section_code','year','metric_code'])]:
    x=pd.read_sql_query(q.replace('GROUPING SETS ((signal_type),(signal_type,metric_code),(signal_type,section_code,year,metric_code))',group),db)
    v=['total','both_evaluable','same_direction','opposite_direction','nc_only_signal','ncf_only_signal','both_no_signal','directional_jaccard']
    compare(x,e[e.grain==grain],cols,v);print('PASS directional',grain,len(x))
x=pd.read_sql_query(query(2),db)
e=pd.read_csv(base/'section_year_metric.csv').rename(columns={'model':'model_code','type':'signal_type','metric':'metric_code'})
compare(x,e,['model_code','signal_type','year','section_code','metric_code'],['evaluable','above','below','not_evaluable','diagnostic','signal_rate']);print('PASS rates',len(x))
x=pd.read_sql_query(query(3),db)
e=pd.read_csv(base/'persistence_by_section_metric.csv').rename(columns={'model':'model_code','type':'signal_type','metric':'metric_code'})
compare(x,e,['model_code','signal_type','section_code','metric_code'],['evaluable_adjacent_pairs','same_direction_adjacent','opposite_adjacent']);print('PASS persistence',len(x))
x=pd.read_sql_query(query(4),db)
r=refs.groupby(['model','region_id','year','section_code','metric_id']).common_distance.agg(['size','mean','max']).reset_index()
e=r.groupby(['model','size']).agg(observations=('mean','size'),median_mean_distance=('mean','median'),max_distance=('max','max')).reset_index().rename(columns={'model':'model_code','size':'baseline_count'})
compare(x,e,['model_code','baseline_count'],['observations','median_mean_distance','max_distance']);print('PASS peers',len(x),len(refs))
x=pd.read_sql_query(query(5),db)
e=pd.read_csv(base/'cluster_profiles.csv');e=e[e.model.isin(['NC','NCF'])].copy();e['model_id']=e.model.map({'NC':1,'NCF':2})
lookup={}
for mid,model in [(1,'NC'),(2,'NCF')]:
    m=json.loads((models/f'{model}_model.json').read_text())
    lookup.update({(mid,f['source_field']):f['feature_no'] for f in m['features']})
e['feature_no']=[lookup[i,j] for i,j in zip(e.model_id,e.feature)];e=e.rename(columns={'cluster':'cluster_no'})
compare(x,e,['model_id','cluster_no','feature_no'],['n','mean','q25','median','q75']); print('PASS profiles',len(x))
x=pd.read_sql_query(query(6),db)
e=pd.read_csv(base/'individual_silhouette_peers.csv');e=e[e.model.isin(['NC','NCF'])].copy();e['model_id']=e.model.map({'NC':1,'NCF':2});e=e.rename(columns={'cluster':'cluster_no'})
compare(x,e,['model_id','region_id','cluster_no'],['silhouette']); print('PASS silhouette',len(x))
# Add unrelated historical/failed runs (identical observation IDs not reused).
db.execute("INSERT INTO dmt.analysis_run VALUES(99,1,?,'success','v1','old')",(params,))
db.execute("INSERT INTO dmt.analysis_run VALUES(100,1,?,'failed','v1','current')",(params,))
for run in [99,100]:
    db.execute("INSERT INTO dmt.metric_observation VALUES(?,?, 'R001',2021,1,100,1)",(100000+run,run))
    db.execute("INSERT INTO dmt.signal_result VALUES(?,'structural','signal',99,5)",(100000+run,))
x=pd.read_sql_query(query(7),db)
assert set(x.analysis_run_id)=={3,4}
e=pd.read_csv(base/'section_year_metric.csv').rename(columns={'model':'model_code','type':'signal_type','metric':'metric_code'}).groupby(['model_code','signal_type','metric_code'])[['above','below','evaluable']].sum().reset_index()
compare(x,e,['model_code','signal_type','metric_code'],['above','below','evaluable']);print('PASS sensitivity primary rows / version and status isolation',len(x))
print('SQLite EXPLAIN QUERY PLAN (not PostgreSQL):')
for r in db.execute('EXPLAIN QUERY PLAN '+query(3)):print(r)
print('PASS: 7 query outputs on historical prepared fixtures; PostgreSQL 18 runtime/plan not tested.')
