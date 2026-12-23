"""Read-only, offline validation using accepted prepared CSV and approved model JSON.
No parsing of original source reports. Run --help for inputs."""
import argparse,csv,hashlib,io,json,statistics,zipfile,platform
from collections import Counter
from decimal import Decimal as D
from pathlib import Path
import numpy as np
import pandas as pd
from scipy.spatial.distance import cdist
from sklearn.metrics import silhouette_samples,adjusted_rand_score
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

METRIC={1:'nominal',2:'share',3:'per_capita',4:'real',5:'plan_execution'}
MODELS=['NC','NCF','NC_K6','NCF_PAM','NC_WARD','NCF_WARD']
EVAL={'above','below','no_signal'}
SIGNAL={'above','below'}
def read(p):
    with open(p,encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def decision(v,b,t):
    if v is None or b is None:return 'not_evaluable',None
    if b<=0:return 'diagnostic',None
    rel=100*(v/b-1)
    return ('above' if rel>=t else 'below' if rel<=-t else 'no_signal'),float(rel)
def agreement(a,b):
    a=np.asarray(a);b=np.asarray(b)
    both=np.isin(a,list(EVAL)) & np.isin(b,list(EVAL))
    x=np.isin(a,list(SIGNAL));y=np.isin(b,list(SIGNAL))
    same=both&x&y&(a==b);opposite=both&x&y&(a!=b)
    union=both&(x|y)
    return dict(total=len(a),both_evaluable=int(both.sum()),nc_only_evaluable=int((np.isin(a,list(EVAL))&~np.isin(b,list(EVAL))).sum()),ncf_only_evaluable=int((np.isin(b,list(EVAL))&~np.isin(a,list(EVAL))).sum()),
                same_direction=int(same.sum()),opposite_direction=int(opposite.sum()),nc_only_signal=int((both&x&~y).sum()),ncf_only_signal=int((both&y&~x).sum()),both_no_signal=int((both&~x&~y).sum()),joint_signal_union=int(union.sum()),directional_jaccard=float(same.sum()/union.sum()) if union.any() else None,
                full_state_agreement=float((a[both]==b[both]).mean()) if both.any() else None)
def main():
    pa=argparse.ArgumentParser(description=__doc__)
    for name in ['mapping','treasury','rosstat','models','prior','out']:pa.add_argument('--'+name,required=True)
    a=pa.parse_args();out=Path(a.out);out.mkdir(parents=True,exist_ok=True)
    mp=read(a.mapping);ids=sorted(r['region_id'] for r in mp);ix={r:i for i,r in enumerate(ids)}
    names={r['region_id']:r['region_name'] for r in mp};tm={r['treasury_source_code'].zfill(2):r['region_id'] for r in mp};rm={r['rosstat_region']:r['region_id'] for r in mp}
    fact={(tm[r['treasury_code'].zfill(2)],int(r['year']),r['section_code']):r for r in read(a.treasury)}
    with zipfile.ZipFile(a.rosstat) as z:ros=list(csv.DictReader(io.StringIO(z.read('regional_panel_2021_2024.csv').decode('utf-8-sig'))))
    pop={(rm[r['region']],int(r['year'])):D(r['population_annual_mean_thousand'])*1000 if r['population_annual_mean_thousand'] else None for r in ros}
    def n(r,k):return D(r[k]) if r[k] else None
    obs={};sections={}
    for (r,y,s),f in fact.items():
        if s=='TOTAL':continue
        sections[s]=f['section_label'];e=n(f,'executed_rub');t=n(fact[r,y,'TOTAL'],'executed_rub');p=pop[r,y];v=n(f,'approved_rub')
        obs.update({(r,y,s,1):e,(r,y,s,2):100*e/t if e is not None and t and t>0 else None,(r,y,s,3):e/p if e is not None and p and p>0 and r!='R033' else None,(r,y,s,4):None,(r,y,s,5):100*e/v if e is not None and v and v>0 else None})
    assert len(mp)==85 and len(fact)==5100 and len(obs)==23800 and len(sections)==14
    keys=sorted(obs);base=pd.DataFrame(keys,columns=['region_id','year','section_code','metric_id']);base['metric']=base.metric_id.map(METRIC);base['region']=base.region_id.map(names)
    models={c:json.loads(Path(a.models,c+'_model.json').read_text()) for c in MODELS}
    mat={};lab={}
    for c,m in models.items():
        vals={(v['region_id'],v['feature_no']):v for v in m['values']}
        mat[c]=np.array([[vals[r,f['feature_no']]['standardized'] for f in m['features']] for r in ids])
        lab[c]=np.array([next(x['cluster_no'] for x in m['assignments'] if x['region_id']==r) for r in ids])
    common=cdist(mat['NC'],mat['NC']);radius=models['NC']['config']['peer_radius']
    assert np.isclose(radius['0.9'],2.020303921111849)
    profiles=[];individual=[];peer_list=[];scenarios=[];outputs={};peer_refs=[];prior=pd.read_csv(a.prior)
    def write(name,obj):pd.DataFrame(obj).to_csv(out/(name+'.csv'),index=False,encoding='utf-8-sig')
    for c in MODELS:
        m=models[c];z=mat[c];l=lab[c];native=cdist(z,z);sil=silhouette_samples(z,l)
        for cluster in sorted(set(l)):
            members=np.flatnonzero(l==cluster)
            for j,f in enumerate(m['features']):
                vs=[v['transformed'] for v in m['values'] if v['feature_no']==f['feature_no'] and l[ix[v['region_id']]]==cluster]
                vs=np.exp(vs) if f['transform']=='ln' else np.asarray(vs)
                profiles.append(dict(model=c,cluster=cluster,n=len(members),feature=f['source_field'],label=f['label'],unit=f['unit'],median=float(np.median(vs)),mean=float(np.mean(vs)),q25=float(np.quantile(vs,.25)),q75=float(np.quantile(vs,.75)),median_standardized=float(np.median(z[members,j]))))
        for i,r in enumerate(ids):
            eligible=[p for p in ids if p!=r and p!='R033' and r!='R033' and l[ix[p]]==l[i]]
            bounded=sorted([p for p in eligible if common[i,ix[p]]<=radius['0.9']],key=lambda p:(native[i,ix[p]],p))
            nearest=bounded[:5]
            individual.append(dict(model=c,region_id=r,region=names[r],cluster=l[i],silhouette=sil[i],scope_eligible=r!='R033',candidate_count=len(bounded),full5=len(nearest)==5,mean_common_distance=np.mean([common[i,ix[p]] for p in nearest]) if nearest else None,fifth_common_distance=common[i,ix[nearest[-1]]] if len(nearest)==5 else None,max_selected_common=max([common[i,ix[p]] for p in nearest],default=None),cluster_mean_common=np.mean([common[i,ix[p]] for p in eligible]) if eligible else None))
            for rank,p in enumerate(nearest,1):peer_list.append(dict(model=c,target=r,peer=p,rank=rank,native_distance=native[i,ix[p]],common_distance=common[i,ix[p]]))
        specs=[(5,'0.9',15)]
        if c in MODELS[:2]:specs += [(7,'0.9',15),(10,'0.9',15),(5,'0.8',15),(5,'0.95',15),(5,'0.9',5),(5,'0.9',10),(5,'0.9',20)]
        for k,q,t in specs:
            peers={r:sorted([p for p in ids if p!=r and p!='R033' and r!='R033' and l[ix[p]]==l[ix[r]] and common[ix[r],ix[p]]<=radius[q]],key=lambda p:(native[ix[r],ix[p]],p)) for r in ids}
            states=[];rel=[];temporal=[];tr=[];refcount=[];baselines=[]
            for r,y,s,mi in keys:
                v=obs[r,y,s,mi];ps=[p for p in peers[r] if obs[p,y,s,mi] is not None][:k] if v is not None else []
                b=statistics.median([obs[p,y,s,mi] for p in ps]) if len(ps)==k else None
                st,de=decision(v,b,t);prev=obs.get((r,y-1,s,mi)) if r!='R033' else None
                tt,td=decision(v,prev,t)
                states.append(st);rel.append(de);temporal.append(tt);tr.append(td);refcount.append(len(ps));baselines.append(float(b) if b is not None else None)
                if c in MODELS[:2] and (k,q,t)==(5,'0.9',15):
                    for rank,p in enumerate(ps,1):
                        peer_refs.append((c,r,y,s,mi,p,rank,float(native[ix[r],ix[p]]),float(common[ix[r],ix[p]])))
            frame=base.copy();frame['structural']=states;frame['structural_delta_pct']=rel;frame['temporal']=temporal;frame['temporal_delta_pct']=tr;frame['ref_count']=refcount;frame['baseline']=baselines
            outputs[c,k,q,t]=frame
            ct=Counter(states);tt=Counter(temporal)
            old=prior[(prior.model==c)&(prior.k==k)&np.isclose(prior.q,float(q))&(prior.threshold==t)].iloc[0]
            assert ct['above']+ct['below']==old.structural_signal and tt['above']+tt['below']==old.temporal_signal
            assert ct['not_evaluable']==old.structural_not_evaluable and tt['not_evaluable']==old.temporal_not_evaluable
            scenarios.append(dict(model=c,k=k,q=q,threshold=t,structural_above=ct['above'],structural_below=ct['below'],structural_no_signal=ct['no_signal'],structural_na=ct['not_evaluable'],structural_diagnostic=ct['diagnostic'],temporal_above=tt['above'],temporal_below=tt['below'],temporal_no_signal=tt['no_signal'],temporal_na=tt['not_evaluable'],potential_targets=sum(len(p)>=k for p in peers.values())))
    write('cluster_profiles',profiles);write('individual_silhouette_peers',individual);write('geometric_peer_members',peer_list);write('sensitivity',scenarios)
    refs=pd.DataFrame(peer_refs,columns=['model','region_id','year','section_code','metric_id','peer_id','rank','native_distance','common_distance'])
    assert not (refs.region_id==refs.peer_id).any() and not refs.region_id.eq('R033').any() and not refs.peer_id.eq('R033').any()
    assert refs.common_distance.max()<=radius['0.9']+1e-12
    refs.to_csv(out/'actual_reference_members.csv.gz',index=False,compression={'method':'gzip','mtime':0},encoding='utf-8')
    main1=outputs['NC',5,'0.9',15];main2=outputs['NCF',5,'0.9',15]
    assert main1.temporal.equals(main2.temporal)
    joined=base.copy()
    for c,m in [('NC',main1),('NCF',main2)]:
        for col in ['structural','structural_delta_pct','temporal','temporal_delta_pct','ref_count','baseline']:joined[c+'_'+col]=m[col]
    joined.to_csv(out/'primary_joined.csv.gz',index=False,compression={'method':'gzip','mtime':0},encoding='utf-8')
    agreements=[]
    for typ in ['structural','temporal']:
        for groups in [[],['metric'],['section_code'],['year'],['section_code','metric'],['section_code','year','metric']]:
            for key,df in (joined.groupby(groups,sort=True) if groups else [('ALL',joined)]):
                key=key if isinstance(key,tuple) else (key,)
                agreements.append(dict(type=typ,grain='+'.join(groups) or 'all',**dict(zip(groups,key)),**agreement(df['NC_'+typ],df['NCF_'+typ])))
    write('nc_ncf_agreement',agreements)
    comp=[]
    for (c,k,q,t),df in outputs.items():
        anchor=outputs[c if c in MODELS[:2] else ('NCF' if c.startswith('NCF') else 'NC'),5,'0.9',15]
        for typ in ['structural','temporal']:
            for metric,d in df.groupby('metric'):
                comp.append(dict(model=c,k=k,q=q,threshold=t,type=typ,metric=metric,**agreement(anchor.loc[d.index,typ],d[typ])))
    write('sensitivity_directional',comp)
    # Persistence = consecutive pairs only, both evaluable; do not treat gaps as no signal.
    persistence=[];series=[]
    for c,df in [('NC',main1),('NCF',main2)]:
        for typ in ['structural','temporal']:
            for (r,s,m),g in df.groupby(['region_id','section_code','metric']):
                g=g.sort_values('year');v=list(g[typ]);eligible=sum(x in EVAL for x in v);sig=sum(x in SIGNAL for x in v)
                pairs=[(x,y) for x,y in zip(v,v[1:]) if x in EVAL and y in EVAL];same=sum(x==y and x in SIGNAL for x,y in pairs)
                series.append(dict(model=c,type=typ,region_id=r,section_code=s,metric=m,evaluable_years=eligible,signal_years=sig,comparable_adjacent_pairs=len(pairs),same_direction_adjacent=same,opposite_adjacent=sum(x in SIGNAL and y in SIGNAL and x!=y for x,y in pairs),states='|'.join(v)))
            for (s,m),g in pd.DataFrame([x for x in series if x['model']==c and x['type']==typ]).groupby(['section_code','metric']):
                persistence.append(dict(model=c,type=typ,section_code=s,metric=m,series_count=len(g),series_two_plus_signals=int((g.signal_years>=2).sum()),series_same_direction_adjacent=int((g.same_direction_adjacent>=1).sum()),evaluable_adjacent_pairs=int(g.comparable_adjacent_pairs.sum()),same_direction_adjacent=int(g.same_direction_adjacent.sum()),opposite_adjacent=int(g.opposite_adjacent.sum())))
    write('persistence_by_section_metric',persistence);write('persistence_series',series)
    by=[]
    for c,df in [('NC',main1),('NCF',main2)]:
        for typ in ['structural','temporal']:
            for (s,y,m),g in df.groupby(['section_code','year','metric']):
                ct=Counter(g[typ]);ev=sum(ct[x] for x in EVAL);by.append(dict(model=c,type=typ,section_code=s,section=sections[s],year=y,metric=m,evaluable=ev,above=ct['above'],below=ct['below'],no_signal=ct['no_signal'],not_evaluable=ct['not_evaluable'],diagnostic=ct['diagnostic'],signal_rate=(ct['above']+ct['below'])/ev if ev else None))
    write('section_year_metric',by)
    # Peer overlap: descriptive geometry, actual references may change by observation.
    gp=pd.DataFrame(peer_list);overlap=[]
    for r in ids:
        x=set(gp.loc[(gp.model=='NC')&(gp.target==r),'peer']);y=set(gp.loc[(gp.model=='NCF')&(gp.target==r),'peer'])
        overlap.append(dict(region_id=r,region=names[r],nc_count=len(x),ncf_count=len(y),intersection=len(x&y),jaccard=len(x&y)/len(x|y) if x|y else None))
    write('peer_overlap',overlap)
    # Observation-specific peer overlap, not just geometric nearest neighbours.
    rr=refs.groupby(['model','region_id','year','section_code','metric_id']).peer_id.agg(set)
    ref_overlap=[]
    for r,y,sec,mi in keys:
        x=rr.get(('NC',r,y,sec,mi),set());z=rr.get(('NCF',r,y,sec,mi),set())
        if len(x)==len(z)==5:
            ref_overlap.append(dict(region_id=r,year=y,section_code=sec,metric=METRIC[mi],intersection=len(x&z),jaccard=len(x&z)/len(x|z)))
    write('actual_peer_overlap',ref_overlap)
    # Consensus structural persistence: same direction in both models and adjacent years.
    both=joined.copy()
    both['consensus']=np.where((both.NC_structural==both.NCF_structural)&both.NC_structural.isin(SIGNAL),both.NC_structural,'other')
    consensus=[]
    for (r,sec,metric),g in both.groupby(['region_id','section_code','metric']):
        g=g.sort_values('year');v=list(g.consensus)
        n=sum(x in SIGNAL for x in v);adj=sum(x==y and x in SIGNAL for x,y in zip(v,v[1:]))
        if n:consensus.append(dict(region_id=r,region=names[r],section_code=sec,section=sections[sec],metric=metric,consensus_years=n,same_direction_adjacent=adj,states='|'.join(v)))
    write('consensus_persistence',consensus)
    ind=pd.DataFrame(individual);summ={}
    for c,g in ind.groupby('model'):
        f=g[g.full5];summ[c]=dict(mean_silhouette=float(g.silhouette.mean()),negative_silhouette=int((g.silhouette<0).sum()),min_silhouette=float(g.silhouette.min()),full5=int(g.full5.sum()),median_mean_common=float(f.mean_common_distance.median()),median_ratio_to_whole_cluster=float((f.mean_common_distance/f.cluster_mean_common).median()))
    summary=dict(geometry=summ,ari_nc_ncf=float(adjusted_rand_score(lab['NC'],lab['NCF'])),agreement=agreement(main1.structural,main2.structural),temporal=agreement(main1.temporal,main2.temporal),actual_peer_overlap_median=float(pd.DataFrame(ref_overlap).jaccard.median()),actual_peer_overlap_n=len(ref_overlap),consensus_adjacent_series=sum(x['same_direction_adjacent']>0 for x in consensus),consensus_adjacent_share_series=sum(x['same_direction_adjacent']>0 and x['metric']=='share' for x in consensus),peer_overlap_full5=float(pd.DataFrame(overlap).query('nc_count==5 and ncf_count==5').jaccard.mean()),same_full5=int(((pd.DataFrame(overlap).nc_count==5)&(pd.DataFrame(overlap).ncf_count==5)).sum()),inputs={str(k):sha(v) for k,v in vars(a).items() if k in ['mapping','treasury','rosstat','prior']},model_hashes={c:sha(Path(a.models,c+'_model.json')) for c in MODELS},python=platform.python_version(),scenarios=len(outputs),checks='20 scenarios match PR9 aggregated counts; temporal equal; reference scope/radius; 23800 grid')
    (out/'summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2),encoding='utf-8')
    # Charts; stable ordering, no randomized display.
    plt.rcParams.update({'font.family':'DejaVu Sans','figure.dpi':150})
    fig,ax=plt.subplots(1,2,figsize=(10,4),sharex=True)
    for axis,c in zip(ax,MODELS[:2]):
        g=ind[ind.model==c]
        for cl,h in g.groupby('cluster'):axis.hist(h.silhouette,bins=np.linspace(-.5,1,16),alpha=.55,label=f'C{cl}')
        axis.axvline(0,color='black',lw=.8);axis.set_title(c);axis.set_xlabel('Individual silhouette');axis.legend()
    ax[0].set_ylabel('Regions');fig.tight_layout();fig.savefig(out/'silhouette.png');plt.close(fig)
    fig,ax=plt.subplots(figsize=(8,4))
    for c in MODELS[:2]:
        g=ind[(ind.model==c)&ind.full5];ax.hist(g.mean_common_distance,bins=np.linspace(0,2.1,15),alpha=.5,label=c)
    ax.set_xlabel('Mean distance to five peers (common NC scale)');ax.set_ylabel('Regions');ax.legend();fig.tight_layout();fig.savefig(out/'peer_distances.png');plt.close(fig)
    b=pd.DataFrame(by);g=b[(b.model=='NC')&(b.type=='structural')&(b.metric=='share')].pivot(index='section_code',columns='year',values='signal_rate')
    fig,ax=plt.subplots(figsize=(7,7));im=ax.imshow(g.values,aspect='auto',vmin=0,vmax=1,cmap='YlOrRd');ax.set_xticks(range(len(g.columns)),g.columns);ax.set_yticks(range(len(g.index)),g.index);ax.set_title('NC structural: expenditure share signal rate');fig.colorbar(im,ax=ax,label='Among evaluable');fig.tight_layout();fig.savefig(out/'section_share_heatmap.png');plt.close(fig)
    sens=pd.DataFrame(scenarios);fig,ax=plt.subplots(figsize=(8,4))
    for c in MODELS[:2]:
        g=sens[(sens.model==c)&(sens.k==5)&(sens.q=='0.9')].sort_values('threshold')
        ax.plot(g.threshold,g.structural_above+g.structural_below,marker='o',label=c)
    ax.set_xlabel('Relative threshold, %');ax.set_ylabel('Structural signals');ax.legend();fig.tight_layout();fig.savefig(out/'threshold_sensitivity.png');plt.close(fig)
    print(json.dumps(summary,ensure_ascii=False,indent=2))
if __name__=='__main__':main()
