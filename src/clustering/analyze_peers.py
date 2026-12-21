"""Audit radius sensitivity and paired peer distances for the saved experiment.
Reads only existing normalized panel and derived comparison CSVs."""
import argparse,csv,json
from pathlib import Path
import numpy as np
from scipy.spatial.distance import cdist
import compare_algorithms as c
import fit_regions as base

def read(path):
    with open(path,encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--panel',required=True);p.add_argument('--region-map',required=True);p.add_argument('--out',required=True);a=p.parse_args()
    o=Path(a.out);panel,_=base.offline_panel(a.panel,a.region_map);base.verify_panel(panel)
    ids=[v['region_id'] for v in panel];idx={v:i for i,v in enumerate(ids)}
    el=np.array([v['eligible'] and v['cross'] for v in panel]);x=base.transformed(panel,base.FEATURES[:-1]);refz=c.matrix(x,base.FEATURES[:-1],'robust','blocks');ref=cdist(refz,refz);cap0=json.load(open(o/'manifest.json',encoding='utf-8'))['radius']
    candidates={r['id']:r for r in read(o/'shortlist.csv')};partitions={r['id']:np.array([int(r[z]) for z in ids]) for r in read(o/'all_partitions.csv') if r['id'] in candidates}
    radii={q:float(np.quantile([np.sort(ref[t,el & (np.arange(len(ids))!=t)])[4] for t in np.flatnonzero(el)],q)) for q in [.8,.9,.95,1.]}
    rows=[];differences=[];paired=[];allsets={}
    for id_,r in [('GLOBAL-NC',None),*candidates.items()]:
        if r:
            features=base.FEATURES[:-1] if r['model']=='NC' else base.FEATURES
            z=c.matrix(base.transformed(panel,features),features,r['scaler'],r['weights']);l=partitions[id_];mode='cluster'
        else:z=refz;l=np.zeros(len(ids),int);mode='global'
        for q,cap in radii.items():
            summ,_,_=c.peer_eval(l,z,ref,el,cap,ids,mode)
            rows.append({'id':id_,'radius_quantile':q,'radius':cap,**{k:v for k,v in summ.items() if k.startswith('bounded')}})
        _,pairs,_=c.peer_eval(l,z,ref,el,cap0,ids,mode)
        _,gp,_=c.peer_eval(np.zeros(len(ids),int),refz,ref,el,cap0,ids,'global')
        eligible_targets=[t for t,(raw,bound) in enumerate(pairs) if len(bound)>=5]
        for t in eligible_targets:
            raw,bound=pairs[t];chosen=bound[:5];g=gp[t][1][:5]
            assert len(g)==5 and t not in chosen and all(el[j] for j in chosen)
            allsets[(id_,t)]=set(chosen)
            mean=float(np.mean(ref[t,chosen]));whole=float(np.mean(ref[t,raw]));glob=float(np.mean(ref[t,g]))
            paired.append({'id':id_,'region_id':ids[t],'selected_distance':mean,'whole_cluster_distance':whole,'global5_distance':glob,'selected_over_global':mean/glob if glob else None,'selected_over_whole':mean/whole if whole else None})
            for k,f in enumerate(base.FEATURES):
                vals=np.array([float(v['values'][f[0]]) for v in panel])
                # Percent points for proportions; log distance for positive skewed levels.
                vv=np.log(vals) if f[2]=='ln' else vals
                differences.append({'id':id_,'target':ids[t],'feature':f[0],'unit':'absolute log difference' if f[2]=='ln' else 'percentage points','nearest5_mean_abs':float(np.mean(np.abs(vv[t]-vv[chosen]))),'whole_mean_abs':float(np.mean(np.abs(vv[t]-vv[raw]))),'global5_mean_abs':float(np.mean(np.abs(vv[t]-vv[g])))})
    c.save_csv(o/'radius_sensitivity.csv',rows);c.save_csv(o/'paired_distances.csv',paired)
    summaries=[]
    for id_ in ['GLOBAL-NC',*candidates]:
        for f in base.FEATURES:
            rr=[v for v in differences if v['id']==id_ and v['feature']==f[0]]
            if rr:summaries.append({'id':id_,'feature':f[0],'unit':rr[0]['unit'],'targets':len(rr),**{key:float(np.median([v[key] for v in rr])) for key in ('nearest5_mean_abs','whole_mean_abs','global5_mean_abs')}})
    c.save_csv(o/'feature_peer_differences.csv',summaries)
    selections=json.load(open(o/'manifest.json',encoding='utf-8'))['chosen'];agree=[]
    for role in ['primary','granular']:
        left=selections['NC'][role];right=selections['NCF'][role]
        if not (left and right):continue
        L,R=left['id'],right['id'];ts=[t for t in range(len(ids)) if (L,t) in allsets and (R,t) in allsets]
        agree.append({'role':role,'common_targets':len(ts),'peer_jaccard_mean':float(np.mean([len(allsets[L,t]&allsets[R,t])/len(allsets[L,t]|allsets[R,t]) for t in ts])),'partition_ari':float(c.adjusted_rand_score(partitions[L],partitions[R]))})
    c.save_csv(o/'nc_ncf_agreement.csv',agree)
    # Numerical invariants, no forced matches to R033.
    assert all(v['selected_over_global'] is None or v['selected_over_global']>=1-1e-10 for v in paired)
    print('PASS: paired global optimum; no self or R033 peers; 4 radius scenarios; per-feature differences; NC/NCF agreement')
if __name__=='__main__':main()
