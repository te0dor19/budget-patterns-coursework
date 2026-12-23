"""Offline-only comparison for NC/NCF using accepted prepared CSV and ODS mapping.
No DB access, no source parsing. Reuses PR #8 feature contract.
"""
from __future__ import annotations
import argparse, csv, hashlib, json, math, sys
from collections import Counter
from pathlib import Path
import numpy as np
from scipy.spatial.distance import cdist
from sklearn.cluster import AgglomerativeClustering,KMeans,DBSCAN,HDBSCAN
from sklearn.metrics import adjusted_rand_score,silhouette_score,calinski_harabasz_score,davies_bouldin_score
from sklearn.decomposition import PCA
from threadpoolctl import threadpool_limits
import fit_regions as base

SEED=base.SEED
REPS=20
KS=range(3,11)
EPS_QUANTILES=(.35,.50,.65,.80,.90,.97)
MIN_SAMPLES=(3,5,7)
HDB_SIZES=(5,6,8,10,12)
SCALERS=('robust','zscore')
WEIGHTS=('features','blocks')
PEER_K=(5,7,10)
# Fixed exploratory distance cap from 90th percentile of global fifth-neighbor distance among eligible NC regions.
# Report uncapped and capped coverage; no economic threshold is asserted.
RADIUS_Q=.90

def sha(path): return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def jsonable(x):
    return json.dumps(x,ensure_ascii=False,sort_keys=True,allow_nan=False,separators=(',',':'))
def save_csv(path,rows):
    if not rows:return
    with open(path,'w',encoding='utf-8-sig',newline='') as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader()
        for row in rows:w.writerow({k:jsonable(v) if isinstance(v,(dict,list)) else v for k,v in row.items()})
def matrix(x,features,scaler,weight):
    z,_,_=base.scale(x,scaler)
    if weight=='blocks':
        counts=Counter(f[3] for f in features); z=z*np.array([1/np.sqrt(counts[f[3]]) for f in features])
    return z

def pam(z,k):
    """Deterministic PAM BUILD + best-improvement SWAP, exact Euclidean distance objective.
    Tie breaks by sorted row IDs. No third-party k-medoids package required."""
    d=cdist(z,z);n=len(z);med=[int(np.argmin(d.sum(axis=0)))]
    while len(med)<k:
        nearest=d[:,med].min(axis=1)
        costs=np.minimum(nearest[:,None],d).sum(axis=0);costs[med]=np.inf
        med.append(int(np.argmin(costs)))
    for _ in range(100):
        med=sorted(med); old=d[:,med].min(axis=1).sum(); best=(old,None,None)
        for i in range(k):
            others=med[:i]+med[i+1:];remain=d[:,others].min(axis=1)
            costs=np.minimum(remain[:,None],d).sum(axis=0);costs[med]=np.inf
            j=int(np.argmin(costs));cost=float(costs[j])
            if cost<best[0]-1e-10:best=(cost,i,j)
        if best[1] is None:break
        med[best[1]]=best[2]
    med=sorted(med);labels=np.argmin(d[:,med],axis=1)
    if len(set(labels))!=k:raise ValueError('PAM produced empty cluster (duplicate points)')
    return labels

def specs():
    for method in ('Ward','K-means','K-medoids'):
        for k in KS:yield method,{'k':k}
    for ms in MIN_SAMPLES:
        for q in EPS_QUANTILES:yield 'DBSCAN',{'min_samples':ms,'eps_quantile':q}
    for size in HDB_SIZES:
        for ms in MIN_SAMPLES:yield 'HDBSCAN',{'min_cluster_size':size,'min_samples':ms}
def fit(z,algo,p):
    extra={}
    if algo=='Ward': l=AgglomerativeClustering(n_clusters=p['k'],linkage='ward',metric='euclidean').fit_predict(z)
    elif algo=='K-means': l=KMeans(n_clusters=p['k'],n_init=15,random_state=SEED,algorithm='lloyd').fit_predict(z)
    elif algo=='K-medoids': l=pam(z,p['k'])
    elif algo=='DBSCAN':
        # kth distance includes self; sklearn's min_samples includes self.
        d=cdist(z,z);eps=float(np.quantile(np.sort(d,axis=1)[:,p['min_samples']-1],p['eps_quantile']))
        extra['eps']=eps
        l=DBSCAN(eps=eps,min_samples=p['min_samples'],metric='euclidean').fit_predict(z)
    else:l=HDBSCAN(min_cluster_size=p['min_cluster_size'],min_samples=p['min_samples'],metric='euclidean',cluster_selection_method='eom',allow_single_cluster=False,n_jobs=1).fit_predict(z)
    l=np.array(l,dtype=int)
    # Stable IDs by first occurrence; noise never relabeled.
    mapping={c:i+1 for i,c in enumerate(sorted(set(l)-{-1},key=lambda c:int(np.flatnonzero(l==c)[0])))}
    return np.array([mapping.get(c,-1) for c in l]),extra
def label_stability(x,features,scaler,weight,algo,p,full,subsets):
    all_ari=[]; both_ari=[]; overlap=[]; noise_agree=[]; jaccard=[]
    for ids in subsets:
        zz=matrix(x[ids],features,scaler,weight); l,_=fit(zz,algo,p); f=full[ids]; both=(l!=-1)&(f!=-1)
        all_ari.append(adjusted_rand_score(f,l))
        overlap.append(float(both.mean()));noise_agree.append(float(np.mean((l==-1)==(f==-1))))
        if len(set(f[both]))>=2 and len(set(l[both]))>=2:both_ari.append(adjusted_rand_score(f[both],l[both]))
        for c in sorted(set(f)-{-1}):
            fmask=f==c
            jaccard.append(max([float(np.sum(fmask&(l==a))/np.sum(fmask|(l==a))) for a in set(l)-{-1}] or [0.]))
    return dict(ari_mean=float(np.mean(all_ari)),ari_p10=float(np.quantile(all_ari,.1)),
                ari_both=float(np.mean(both_ari)) if both_ari else None,ari_both_valid=len(both_ari),
                assigned_overlap=float(np.mean(overlap)),noise_agreement=float(np.mean(noise_agree)),
                jaccard=float(np.mean(jaccard)) if jaccard else None)

def peer_eval(l,z,ref,eligible,cap,ids,mode='cluster'):
    # Rank by the fitted representation, constrain metric-independent reference distance.
    # No geographic cross-source mismatch is allowed. All comparisons leave out the target.
    native=cdist(z,z);common=ref; pairs=[];summ={}
    for t in range(len(l)):
        allowed=eligible[t] and (l[t]!=-1 or mode=='global')
        candidate=np.flatnonzero(eligible & (np.arange(len(l))!=t) & ((l==l[t]) if mode=='cluster' else True)) if allowed else np.array([],dtype=int)
        candidate=sorted(candidate,key=lambda j:(native[t,j],ids[j]))
        bounded=[j for j in candidate if common[t,j]<=cap+1e-12]
        pairs.append((candidate,bounded))
    for k in PEER_K:
        raw=[t for t,(a,b) in enumerate(pairs) if len(a)>=k]
        good=[t for t,(a,b) in enumerate(pairs) if len(b)>=k]
        kth=[common[t,pairs[t][0][k-1]] for t in raw] # rank under native metric
        capped=[float(np.mean(common[t,pairs[t][1][:k]])) for t in good]
        # Distances among all available cluster members (eligible leave-one-out).
        all_mean=[float(np.mean(common[t,a])) for t,(a,b) in enumerate(pairs) if len(a)>0]
        summ.update({f'raw{k}':len(raw),f'bounded{k}':len(good),
                     f'k{k}_uncapped_p90':float(np.quantile(kth,.9)) if kth else None,
                     f'k{k}_mean_distance':float(np.median(capped)) if capped else None})
    summ['whole_cluster_median_mean_distance']=float(np.median(all_mean)) if all_mean else None
    return summ,pairs,native

def evaluate(l,z,ref,eligible,cap,ids):
    assigned=l!=-1; groups=sorted(set(l)-{-1});counts={str(c):int(np.sum(l==c)) for c in groups}
    sizes=[int(np.sum((l==c)&eligible)) for c in groups]
    valid=len(groups)>=2 and int(assigned.sum())>len(groups)
    distances=[float(np.mean(ref[np.ix_(np.where(l==c)[0],np.where(l==c)[0])][np.triu_indices(int(np.sum(l==c)),1)])) for c in groups if np.sum(l==c)>1]
    pair_values=np.concatenate([ref[np.ix_(np.where(l==c)[0],np.where(l==c)[0])][np.triu_indices(int(np.sum(l==c)),1)] for c in groups if np.sum(l==c)>1]) if distances else np.array([])
    peers,_,_=peer_eval(l,z,ref,eligible,cap,ids)
    return dict(clusters=len(groups),assigned=int(assigned.sum()),noise=int((~assigned).sum()),noise_pct=float((~assigned).mean()*100),
        sizes=counts,eligible_sizes=sizes,max_size=max(counts.values(),default=0),min_size=min(counts.values(),default=0),
        max_share=max(counts.values(),default=0)/len(l),
        silhouette=float(silhouette_score(z[assigned],l[assigned])) if valid else None,
        silhouette_common=float(silhouette_score(ref[np.ix_(assigned,assigned)],l[assigned],metric='precomputed')) if valid else None,
        db=float(davies_bouldin_score(z[assigned],l[assigned])) if valid else None,
        ch=float(calinski_harabasz_score(z[assigned],l[assigned])) if valid else None,
        pair_median=float(np.median(pair_values)) if len(pair_values) else None,
        pair_p90=float(np.quantile(pair_values,.9)) if len(pair_values) else None,
        wss=sum(float(np.sum((z[l==c]-z[l==c].mean(axis=0))**2)) for c in groups),
        **peers)

def choose(rows,global_n,granular=False):
    # Budget-blind: must be real clustering, <=10% noise, ARI>=0.60 and >=90% of achievable radius-capped coverage.
    valid=[r for r in rows if r['clusters']>=2 and r['noise_pct']<=10 and r['ari_mean']>=.60 and r['bounded5']>=math.ceil(.9*global_n)]
    if granular:valid=[r for r in valid if r['max_share']<=.65]
    if not valid:return None
    # Prefer broad coverage, within two targets prefer stability, then proximity and common-space separation.
    maxcov=max(r['bounded5'] for r in valid);valid=[r for r in valid if r['bounded5']>=maxcov-2]
    maxari=max(r['ari_mean'] for r in valid);valid=[r for r in valid if r['ari_mean']>=maxari-.05]
    return min(valid,key=lambda r:(r['k5_mean_distance'], -r['silhouette_common'], -r['bounded5'],-r['ari_mean'],r['id']))

def profile_rows(row,l,panel,features,z):
    result=[]
    for c in sorted(set(l)):
        mask=l==c
        values={f[0]:float(np.median([float(p['values'][f[0]]) for p,m in zip(panel,mask) if m])) for f in features}
        result.append({'id':row['id'],'model':row['model'],'algorithm':row['algorithm'],'cluster':int(c),'size':int(mask.sum()),
                       'eligible':sum(p['eligible'] for p,m in zip(panel,mask) if m),'medians_original':values,
                       'members':[p['region_id'] for p,m in zip(panel,mask) if m]})
    return result

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--panel',required=True);parser.add_argument('--region-map',required=True);parser.add_argument('--out',required=True)
    arg=parser.parse_args();out=Path(arg.out);out.mkdir(parents=True,exist_ok=True)
    panel,catalog=base.offline_panel(arg.panel,arg.region_map);base.verify_panel(panel)
    ids=[p['region_id'] for p in panel];eligible=np.array([p['eligible'] and p['cross'] for p in panel]);assert eligible.sum()==84
    features_nc=base.FEATURES[:-1];xn=base.transformed(panel,features_nc);assert np.isfinite(xn).all()
    refz=matrix(xn,features_nc,'robust','blocks');ref=cdist(refz,refz);np.fill_diagonal(ref,0)
    cap=float(np.quantile([np.sort(ref[t,eligible & (np.arange(len(ids))!=t)])[4] for t in np.flatnonzero(eligible)],RADIUS_Q))
    global_stats,_,_=peer_eval(np.zeros(len(ids),int),refz,ref,eligible,cap,ids,'global')
    rng=np.random.default_rng(SEED);subsets=[np.sort(rng.choice(len(ids),int(np.ceil(.8*len(ids))),replace=False)) for _ in range(REPS)]
    rows=[];labels={};vectors={};inputs={}
    for model,features in [('NC',features_nc),('NCF',base.FEATURES)]:
        x=base.transformed(panel,features);assert np.isfinite(x).all()
        inputs[model]=x
        for sc in SCALERS:
            for wt in WEIGHTS:
                z=matrix(x,features,sc,wt);vectors[(model,sc,wt)]=z
                for algo,p in specs():
                    id_=f"{model}-{sc}-{wt}-{algo}-{len(rows)+1:03}"
                    l,extra=fit(z,algo,p)
                    a={'id':id_,'model':model,'scaler':sc,'weights':wt,'algorithm':algo,'params':p,'eps':extra.get('eps'),
                       **evaluate(l,z,ref,eligible,cap,ids)}
                    a.update(label_stability(x,features,sc,wt,algo,p,l,subsets));rows.append(a);labels[id_]=l
                print(model,sc,wt,len(rows),flush=True)
    save_csv(out/'candidates.csv',rows)
    # Every candidate's partition, exact parameters in candidates.csv.
    save_csv(out/'all_partitions.csv',[{'id':r['id'],**{id_:int(c) for id_,c in zip(ids,labels[r['id']])}} for r in rows])
    chosen={};short=[]
    for model in ('NC','NCF'):
        rr=[r for r in rows if r['model']==model]
        for algo in ('Ward','K-means','K-medoids','DBSCAN','HDBSCAN'):
            group=[r for r in rr if r['algorithm']==algo]
            pick=choose(group,global_stats['bounded5'])
            if pick is None:
                # Best diagnostic based on coverage, then stability; never label feasible.
                pick=max(group,key=lambda r:(r['clusters']>=2,r['bounded5'],r['ari_mean'],-r['noise_pct']))
                short.append({**pick,'role':'diagnostic (fails gate)'})
            else:short.append({**pick,'role':'algorithm finalist'})
        chosen[model]={'primary':choose(rr,global_stats['bounded5']),'granular':choose(rr,global_stats['bounded5'],True)}
        for role,r in chosen[model].items():
            if r:short.append({**r,'role':role})
        orig=next(r for r in rr if r['algorithm']=='Ward' and r['scaler']=='robust' and r['weights']=='features' and r['params']=={'k':3})
        short.append({**orig,'role':'PR8 baseline'})
    save_csv(out/'shortlist.csv',short)
    # Coverage and neighborhood distances on common NC metric across models; explicit member IDs.
    profiles=[];assignments=[];peer_rows=[];seen=set()
    for r in short:
        if r['id'] in seen:continue
        seen.add(r['id']);l=labels[r['id']];z=vectors[(r['model'],r['scaler'],r['weights'])]
        features=features_nc if r['model']=='NC' else base.FEATURES
        profiles.extend(profile_rows(r,l,panel,features,z))
        summ,pairs,native=peer_eval(l,z,ref,eligible,cap,ids)
        for t,(a,b) in enumerate(pairs):
            assignments.append({'id':r['id'],'region_id':ids[t],'region_name':panel[t]['name'],'cluster':int(l[t]),'scope_eligible':bool(eligible[t]),'raw_peers':len(a),'bounded_peers':len(b)})
            for rank,j in enumerate(b[:10],1):peer_rows.append({'id':r['id'],'region_id':ids[t],'peer_id':ids[j],'rank':rank,'native_distance':float(native[t,j]),'common_distance':float(ref[t,j])})
    _,gp,gn=peer_eval(np.zeros(len(ids),int),refz,ref,eligible,cap,ids,'global')
    for t,(a,b) in enumerate(gp):
        for rank,j in enumerate(b[:10],1):peer_rows.append({'id':'GLOBAL-NC','region_id':ids[t],'peer_id':ids[j],'rank':rank,'native_distance':float(gn[t,j]),'common_distance':float(ref[t,j])})
    save_csv(out/'profiles.csv',profiles);save_csv(out/'shortlist_assignments.csv',assignments);save_csv(out/'nearest_peers.csv',peer_rows)
    manifest={'seed':SEED,'repeats':REPS,'subsample_size':len(subsets[0]),'input_sha256':sha(arg.panel),'mapping_sha256':sha(arg.region_map),
              'base_script_sha256':sha(base.__file__),'comparison_sha256':sha(__file__),'environment':base.environment(),'candidates':len(rows),
              'eligible':int(eligible.sum()),'reference':'NC robust equal blocks Euclidean','radius_quantile':RADIUS_Q,'radius':cap,
              'global':global_stats,'chosen':chosen,'gate':'at least 2 groups; noise<=10%; mean ARI>=0.60; bounded5>=90% of global; granular additionally largest_share<=65%; within 2 coverage, within .05 ARI, min median mean peer distance, then common silhouette'}
    (out/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf-8')
    plots(out,rows,short,labels,refz,panel,chosen,global_stats)
    print(json.dumps(manifest['chosen'],ensure_ascii=False,indent=2));print('global',global_stats,'cap',cap)
def plots(out,rows,short,labels,refz,panel,chosen,global_stats):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    methods=['Ward','K-means','K-medoids','DBSCAN','HDBSCAN'];colors=dict(zip(methods,['#3973ac','#35a27e','#b37e32','#9a69bd','#d26767']))
    plt.rcParams.update({'font.size':10,'axes.spines.top':False,'axes.spines.right':False})
    fig,ax=plt.subplots(1,2,figsize=(12,5),sharey=True)
    for a,m in zip(ax,['NC','NCF']):
        for method in methods:
            s=[r for r in rows if r['model']==m and r['algorithm']==method and r['clusters']>=2]
            a.scatter([r['max_share']*100 for r in s],[r['bounded5'] for r in s],s=22,alpha=.5,label=method,c=colors[method])
        a.axhline(global_stats['bounded5'],color='gray',linestyle='--',label='Global NC')
        a.axvline(65,color='gray',linestyle=':');a.set(title=m,xlabel='Largest cluster (% of 85)',ylabel='Eligible targets with 5 capped peers (of 84)');a.grid(alpha=.15)
    ax[1].legend(fontsize=8,loc='lower right');fig.suptitle('Coverage versus cluster concentration (all valid partitions)');fig.tight_layout();fig.savefig(out/'coverage_concentration.png',dpi=180);plt.close(fig)
    pca=PCA(n_components=2);p=pca.fit_transform(refz)
    fig,ax=plt.subplots(2,2,figsize=(13,10))
    for a,m,role in [(ax[0,0],'NC','baseline'),(ax[0,1],'NC','granular'),(ax[1,0],'NCF','baseline'),(ax[1,1],'NCF','granular')]:
        r=(next(r for r in short if r['model']==m and r['role']=='PR8 baseline') if role=='baseline' else chosen[m]['granular'] or chosen[m]['primary'])
        if r is None:a.set_title(m+' no candidate');continue
        l=labels[r['id']]
        for c in sorted(set(l)):
            a.scatter(p[l==c,0],p[l==c,1],s=35,label=('Noise' if c==-1 else f'C{c} ({sum(l==c)})'),color='#999999' if c==-1 else None)
        a.set(title=f"{m} {role}: {r['algorithm']} / {r['clusters']} groups",xlabel=f'PC1 ({pca.explained_variance_ratio_[0]:.1%})',ylabel=f'PC2 ({pca.explained_variance_ratio_[1]:.1%})');a.legend(fontsize=8);a.grid(alpha=.15)
    fig.suptitle('Identical NC reference PCA; projection for illustration, not clustering input');fig.tight_layout();fig.savefig(out/'pca_partitions.png',dpi=180);plt.close(fig)
    fig,ax=plt.subplots(figsize=(12,6));r=[r for r in short if r['role'] in ('algorithm finalist','diagnostic (fails gate)')]
    ticks=[f"{v['model']} {v['algorithm']}" for v in r];x=np.arange(len(r));w=.24
    for j,k in enumerate(PEER_K):ax.bar(x+(j-1)*w,[v[f'bounded{k}'] for v in r],w,label=f'{k} peers')
    ax.axhline(global_stats['bounded5'],color='gray',linestyle='--');ax.set(xticks=x,xticklabels=ticks,ylabel='Targets with enough capped peers (84 eligible)',title='Coverage of individual peer sets by algorithm finalist');ax.tick_params(axis='x',rotation=35);ax.legend();ax.grid(axis='y',alpha=.15);fig.tight_layout();fig.savefig(out/'peer_coverage.png',dpi=180);plt.close(fig)
if __name__=='__main__':
    with threadpool_limits(limits=1):main()
