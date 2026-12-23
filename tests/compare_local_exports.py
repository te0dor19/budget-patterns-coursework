"""Compare seven local pgAdmin CSV exports to PR10 offline artifacts; never writes DB.
python tests/compare_local_exports.py exports expected
Exports: 01_directional_agreement.csv ... 07_sensitivity.csv.
Requires pandas and numpy; IDs 1/2 are the confirmed model IDs (not analysis run IDs).
"""
import argparse
from pathlib import Path
import pandas as pd
pa=argparse.ArgumentParser();pa.add_argument('exports',type=Path);pa.add_argument('expected',type=Path);a=pa.parse_args()
def read(p):return pd.read_csv(p,encoding='utf-8-sig')
def check(x,y,keys,values):
    cols=keys+values
    x=x[cols].sort_values(keys,na_position='last').reset_index(drop=True)
    y=y[cols].sort_values(keys,na_position='last').reset_index(drop=True)
    assert not x.duplicated(keys).any(),f'duplicate keys {keys}'
    pd.testing.assert_frame_equal(x,y,check_dtype=False,rtol=1e-10,atol=1e-9)
def export(n,name):return read(a.exports/f'{n:02d}_{name}.csv')
def expected(name):return read(a.expected/name)
x=export(1,'directional_agreement')
y=expected('nc_ncf_agreement.csv').rename(columns={'type':'signal_type','metric':'metric_code'})
y=y[y.grain.isin(['all','metric','section_code+year+metric'])]
check(x,y,['signal_type','metric_code','section_code','year'],['total','both_evaluable','same_direction','opposite_direction','nc_only_signal','ncf_only_signal','both_no_signal','directional_jaccard']);print('PASS agreement',len(x))
x=export(2,'signal_rates')
rates=expected('section_year_metric.csv').rename(columns={'model':'model_code','type':'signal_type','metric':'metric_code'})
check(x,rates,['model_code','signal_type','year','section_code','metric_code'],['evaluable','above','below','not_evaluable','diagnostic','signal_rate']);print('PASS rates',len(x))
x=export(3,'persistence')
y=expected('persistence_by_section_metric.csv').rename(columns={'model':'model_code','type':'signal_type','metric':'metric_code'})
check(x,y,['model_code','signal_type','section_code','metric_code'],['evaluable_adjacent_pairs','same_direction_adjacent','opposite_adjacent']);print('PASS persistence',len(x))
x=export(4,'peer_distances')
r=expected('actual_reference_members.csv.gz').groupby(['model','region_id','year','section_code','metric_id']).common_distance.agg(['size','mean','max']).reset_index()
y=r.groupby(['model','size']).agg(observations=('mean','size'),median_mean_distance=('mean','median'),max_distance=('max','max')).reset_index().rename(columns={'model':'model_code','size':'baseline_count'})
check(x,y,['model_code','baseline_count'],['observations','median_mean_distance','max_distance']);print('PASS common NC distances',len(x))
x=export(5,'cluster_profiles')
y=expected('cluster_profiles.csv');y=y[y.model.isin(['NC','NCF'])].copy()
mapping=expected('feature_mapping.csv')
y=y.merge(mapping,on=['model','feature'],validate='many_to_one').rename(columns={'cluster':'cluster_no'})
check(x,y,['model_id','cluster_no','feature_no','transform_code'],['n','mean','q25','median','q75']);print('PASS profiles',len(x))
x=export(6,'silhouette')
y=expected('individual_silhouette_peers.csv');y=y[y.model.isin(['NC','NCF'])].copy();y['model_id']=y.model.map({'NC':1,'NCF':2});y=y.rename(columns={'cluster':'cluster_no'})
check(x,y,['model_id','region_id','cluster_no'],['silhouette']);print('PASS silhouette',len(x))
x=export(7,'sensitivity')
keys=['model_code','k','q','threshold']
assert len(x)==200 and x.analysis_run_id.nunique()==20
assert not x.duplicated(keys+['signal_type','metric_code']).any()
assert (x.groupby('analysis_run_id').size()==10).all()
assert (x.groupby(keys).analysis_run_id.nunique()==1).all()
y=expected('sensitivity.csv').rename(columns={'model':'model_code'})
rows=[]
for r in y.to_dict('records'):
    for typ in ['structural','temporal']:
        rows.append({**{k:r[k] for k in keys},'signal_type':typ,'above':r[typ+'_above'],'below':r[typ+'_below'],'evaluable':r[typ+'_above']+r[typ+'_below']+r[typ+'_no_signal']})
check(x.groupby(keys+['signal_type'],as_index=False)[['above','below','evaluable']].sum(),pd.DataFrame(rows),keys+['signal_type'],['above','below','evaluable'])
main=x[(x.model_code.isin(['NC','NCF']))&(x.k==5)&(x.q==.9)&(x.threshold==15)]
check(main,rates.groupby(['model_code','signal_type','metric_code'],as_index=False)[['above','below','evaluable']].sum(),['model_code','signal_type','metric_code'],['above','below','evaluable'])
print('PASS sensitivity: 20 scenario totals, 2 primary scenario metric groups')
print('PASS all seven exports (aggregate analytical equivalence; not row-level signal/peer equivalence).')
