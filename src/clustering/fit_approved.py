"""Approved six specifications; legacy Ward loader retained for historical reproducibility."""
from fit_regions import *
import fit_regions as base
import compare_algorithms as cmp
from scipy.spatial.distance import cdist
VERSION="approved-two-level-v1"
SPECS=[
 ("NC","NC","robust","blocks","K-means",3),
 ("NCF","NCF","robust","features","K-means",3),
 ("NC_K6","NC","robust","blocks","K-means",6),
 ("NCF_PAM","NCF","zscore","features","K-medoids",3),
 ("NC_WARD","NC","robust","features","Ward",3),
 ("NCF_WARD","NCF","robust","features","Ward",3)]
def code_sha():
    return digest({n:hashlib.sha256(Path(__file__).with_name(n).read_bytes()).hexdigest() for n in ("fit_approved.py","fit_regions.py","compare_algorithms.py")})
def train_approved(panel,catalog,spec):
    tag,family,sc,wt,algo,k=spec
    features=FEATURES if family=="NCF" else FEATURES[:-1]
    full=transformed(panel,features); complete=np.isfinite(full).all(axis=1)
    if complete.sum()<30: raise ValueError("Insufficient complete regions")
    x=full[complete]; ids=[a["region_id"] for a,m in zip(panel,complete) if m]
    elig=np.array([a["eligible"] and a["cross"] for a,m in zip(panel,complete) if m])
    z,center,scales=scale(x,sc); counts=Counter(f[3] for f in features)
    weights=np.array([1/np.sqrt(counts[f[3]]) if wt=="blocks" else 1. for f in features])
    z=z*weights; l,_=cmp.fit(z,algo,{"k":k})
    clusters=profile(x,z,l,elig,features,ids); assigned={r:(int(c),v) for r,c,v in zip(ids,l,z)}
    centroid={c["cluster_no"]:np.array(c["centroid"]) for c in clusters}
    rows=[dict(feature_no=j+1,indicator_id=catalog[f[0]],source_field=f[0],transform=f[2],block=f[3],label=f[1],unit=f[4],center=float(center[j]),scale=float(scales[j]),weight=float(weights[j])) for j,f in enumerate(features)]
    assignments=[]; values=[]
    for a,row,ok in zip(panel,full,complete):
        r=a["region_id"]; c,v=assigned[r] if ok else (None,None)
        assignments.append(dict(region_id=r,cluster_no=c,status="assigned" if ok else "excluded",distance=float(np.linalg.norm(v-centroid[c])) if ok else None,reason=None if ok and a["eligible"] and a["cross"] else "Scope guard" if ok else "Incomplete features: no imputation"))
        for j in range(len(features)):
            present=np.isfinite(row[j])
            values.append(dict(region_id=r,feature_no=j+1,transformed=float(row[j]) if present else None,standardized=float(v[j]) if ok else None,status="observed" if ok else "excluded" if present else "missing",reason=None if ok else "Incomplete features"))
    rng=np.random.default_rng(SEED); subsets=[np.sort(rng.choice(len(ids),int(np.ceil(.8*len(ids))),replace=False)) for _ in range(cmp.REPS)]
    selected=dict(k=k,silhouette=float(silhouette_score(z,l)),calinski_harabasz=float(calinski_harabasz_score(z,l)),davies_bouldin=float(davies_bouldin_score(z,l)),sizes={str(c["cluster_no"]):c["size"] for c in clusters},eligible_sizes={str(c["cluster_no"]):c["eligible_size"] for c in clusters},**cmp.label_stability(x,features,sc,wt,algo,{"k":k},l,subsets))
    config=dict(model_code=tag,family=family,base_year=BASE_YEAR,feature_spec_version=VERSION,algorithm=algo,scale="median_iqr" if sc=="robust" else "zscore",weights=wt,k=k,n_init=15 if algo=="K-means" else None,seed=SEED,missing_policy="complete_case_no_imputation",role="primary" if tag in ("NC","NCF") else "sensitivity",comparison_commit="5b8472ed53498712e43ad725022bb76f44ce5505",features=rows,input_sha256=digest([{**a,"values":{k:decimal_string(v) for k,v in a["values"].items()}} for a in panel]))
    return dict(config=config,features=rows,assignments=assignments,values=values,clusters=clusters,validation=dict(selected=selected,assigned=int(complete.sum()),excluded=int((~complete).sum())))
def fit_all(panel,catalog):
    verify_panel(panel); models=[train_approved(panel,catalog,s) for s in SPECS]
    nc=models[0]; eligible={a["region_id"] for a in panel if a["eligible"] and a["cross"]}
    vectors={r:[] for r in sorted(eligible)}
    for v in nc["values"]:
        if v["region_id"] in vectors and v["standardized"] is not None:vectors[v["region_id"]].append(v["standardized"])
    z=np.array([v for v in vectors.values() if len(v)==len(nc["features"])])
    if len(z)<6: raise ValueError("Insufficient scope-compatible NC vectors")
    fifth=np.sort(cdist(z,z),axis=1)[:,5]
    for m in models:
        m["config"]["peer_radius"]={str(q):float(np.quantile(fifth,q)) for q in (.8,.9,.95)}
    return models

def model_rows(model):
    m=model; rows={}
    rows["model_feature"]=[(f["feature_no"],f["indicator_id"],f["transform"],{"source_field":f["source_field"],"block":f["block"],"weight":f["weight"],"weight_semantics":"coordinate multiplier","unit":f["unit"]},m["config"]["scale"],num(f["center"]),num(f["scale"])) for f in m["features"]]
    rows["cluster"]=[(p["cluster_no"],p["name"],p["description"]) for p in m["clusters"]]
    rows["region_cluster"]=[(a["region_id"],a["cluster_no"],a["status"],num(a["distance"]),a["reason"]) for a in m["assignments"]]
    rows["model_feature_value"]=[(a["region_id"],a["feature_no"],num(a["transformed"]),num(a["standardized"]),a["status"],a["reason"]) for a in m["values"]]
    rows["cluster_centroid"]=[(p["cluster_no"],j+1,num(v)) for p in m["clusters"] for j,v in enumerate(p["centroid"])]
    return rows
# Explicit fixed column names. No interpolated user input.
COLS={
    "model_feature":"feature_no,indicator_id,transform_code,transform_params,scaling_method,center,scale",
    "cluster":"cluster_no,cluster_name,description",
    "region_cluster":"region_id,cluster_no,assignment_status,distance,reason",
    "model_feature_value":"region_id,feature_no,transformed_value,standardized_value,value_status,reason",
    "cluster_centroid":"cluster_no,feature_no,centroid_value"}
ORDER={"model_feature":"feature_no","cluster":"cluster_no","region_cluster":"region_id","model_feature_value":"region_id,feature_no","cluster_centroid":"cluster_no,feature_no"}
def verify_persisted(cur,mid,model):
    for table,rows in model_rows(model).items():
        cur.execute(f"SELECT {COLS[table]} FROM dds.{table} WHERE model_id=%s ORDER BY {ORDER[table]}",(mid,))
        actual=cur.fetchall()
        if actual!=rows: raise ValueError(f"Persisted payload mismatch: {table}, model {mid}")
def save_model(cur,run_id,m,env):
    from psycopg.types.json import Jsonb
    cfg=m["config"]; config_sha=digest(cfg); env_sha=digest(env); code=code_sha(); artifact_sha=digest(m)
    cur.execute("""SELECT model_id,model_artifact_sha256,algorithm_params,validation_metrics,model_code,base_year,algorithm,random_seed,missing_policy,feature_spec_version
        FROM dds.clustering_model WHERE run_id=%s AND model_config_sha256=%s AND code_commit=%s AND environment_sha256=%s AND model_status='fitted'""",
        (run_id,config_sha,code,env_sha))
    existing=cur.fetchone()
    params={"config":cfg,"selected_k":m["validation"]["selected"]["k"],"environment":env,"artifact_encoding":"UTF-8 canonical JSON, no final newline"}
    metadata=(artifact_sha,params,m["validation"],cfg["model_code"],BASE_YEAR,cfg["algorithm"],SEED,cfg["missing_policy"],VERSION)
    if existing:
        if existing[1:]!=metadata: raise ValueError("Idempotency mismatch: existing artifact/config/metadata differs")
        verify_persisted(cur,existing[0],m)
        print("SKIPPED",cfg["model_code"],"model_id",existing[0])
        return existing[0],"SKIPPED"
    cur.execute("""INSERT INTO dds.clustering_model
        (run_id,base_year,model_code,algorithm,algorithm_params,random_seed,missing_policy,feature_spec_version,
         code_commit,environment_sha256,model_config_sha256,trained_at,model_status,validation_metrics,model_artifact_sha256)
        VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,clock_timestamp(),'building',%s,%s) RETURNING model_id""",
        (run_id,BASE_YEAR,cfg["model_code"],cfg["algorithm"],Jsonb(params),SEED,cfg["missing_policy"],VERSION,code,env_sha,config_sha,Jsonb(m["validation"]),artifact_sha))
    mid=cur.fetchone()[0]
    for table,rows in model_rows(m).items():
        n=len(rows[0])+1
        cur.executemany(f"INSERT INTO dds.{table}(model_id,{COLS[table]}) VALUES({','.join(['%s']*n)})",
            [(mid,*(Jsonb(x) if isinstance(x,dict) else x for x in row)) for row in rows])
    verify_persisted(cur,mid,m)
    cur.execute("UPDATE dds.clustering_model SET model_status='fitted' WHERE model_id=%s AND model_status='building'",(mid,))
    if cur.rowcount!=1: raise ValueError("Model did not publish")
    print("BUILT",cfg["model_code"],"model_id",mid,"(pending transaction commit)")
    return mid,"LOADED"

def main():
    p=argparse.ArgumentParser(description=__doc__); p.add_argument("--run-id",type=int);p.add_argument("--env",default=".env");p.add_argument("--out",required=True);p.add_argument("--offline-csv");p.add_argument("--region-map");p.add_argument("--verify-repeat",action="store_true");a=p.parse_args()
    with threadpool_limits(limits=1):
        env=environment()
        if a.offline_csv:
            if a.run_id or not a.region_map or a.verify_repeat:p.error("offline requires region-map only")
            panel,catalog=offline_panel(a.offline_csv,a.region_map); models=fit_all(panel,catalog); outcomes=[]
        else:
            if not a.run_id:p.error("explicit DDS run-id needed")
            with connect(a.env) as conn, conn.transaction(), conn.cursor() as cur:
                cur.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
                cur.execute("SELECT pg_advisory_xact_lock(182026,3)")
                panel,catalog=database_panel(cur,a.run_id)
                models=fit_all(panel,catalog); before=fingerprint(cur) if a.verify_repeat else None
                outcomes=[save_model(cur,a.run_id,m,env) for m in models]
                if a.verify_repeat and (before!=fingerprint(cur) or any(s!="SKIPPED" for _,s in outcomes)):raise ValueError("Idempotency failure")
        out=Path(a.out);out.mkdir(parents=True,exist_ok=True)
        for m in models:
            (out/(m["config"]["model_code"]+"_model.json")).write_text(canonical(m),encoding="utf-8")
            print(m["config"]["model_code"],m["validation"]["selected"]["sizes"],m["validation"]["selected"]["silhouette"])
        (out/"manifest.json").write_text(canonical(dict(run_id=a.run_id,outcomes=outcomes,code_sha256=code_sha(),environment=env,models=[dict(code=m["config"]["model_code"],sha=digest(m),metrics=m["validation"]["selected"],radius=m["config"]["peer_radius"]) for m in models])),encoding="utf-8")
        print("PASS offline" if a.offline_csv else "PASS committed",outcomes)
if __name__=="__main__":main()
