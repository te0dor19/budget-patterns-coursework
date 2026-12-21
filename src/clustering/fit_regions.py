"""Reproducible Ward NC/NCF models on one immutable DDS snapshot (or offline CSV audit).
Python 3.12. No source parsing or DDL. Writes only the six DDS clustering tables."""
from __future__ import annotations
import argparse, csv, getpass, hashlib, importlib.metadata, io, json, os, platform, sys, zipfile
from collections import Counter
from decimal import Decimal
from pathlib import Path
import numpy as np
from sklearn.cluster import AgglomerativeClustering, KMeans
from sklearn.metrics import adjusted_rand_score, silhouette_score, calinski_harabasz_score, davies_bouldin_score
from threadpoolctl import threadpool_limits, threadpool_info

BASE_YEAR = 2021
SEED = 20261221
KS = tuple(range(3, 9))
REPEATS = 30
MIN_ELIGIBLE = 6  # 5 other peers for an eligible target, not a normative threshold
VERSION = "nc-ncf-proxy-2021-v1"
# DDS source_field (stable catalog), Russian label, transform, block, units after DDS conversion.
FEATURES = [
    ("below_working_age_pct", "моложе трудоспособного возраста", "identity", "needs", "%"),
    ("above_working_age_pct", "старше трудоспособного возраста", "identity", "needs", "%"),
    ("urban_share_pct", "городское население", "identity", "settlement", "%"),
    ("density_land_2021_person_km2", "расчётная плотность", "ln", "settlement", "чел./км²"),
    ("population_annual_mean_thousand", "среднегодовое население", "ln", "settlement", "чел."),
    ("fixed_basket_relative_rf_pct", "стоимость набора к РФ", "identity", "cost", "% РФ"),
    ("grp_per_capita_rub", "ВРП на душу", "ln", "capacity_proxy", "руб./чел."),
]
def canonical(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False)
def digest(obj): return hashlib.sha256(canonical(obj).encode("utf-8")).hexdigest()
def decimal_string(v):
    return None if v is None else format(Decimal(str(v)).normalize(), "f")
def num(v): return None if v is None else Decimal(str(float(v)))
def code_sha(): return hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
def environment():
    packages = {}
    for p in ("numpy","scipy","scikit-learn","joblib","threadpoolctl","psycopg","psycopg-binary","python-dotenv"):
        try: packages[p]=importlib.metadata.version(p)
        except importlib.metadata.PackageNotFoundError: packages[p]=None
    libs = [{k:v for k,v in x.items() if k in ("internal_api","prefix","version","architecture","threading_layer")} for x in threadpool_info()]
    return {"python":platform.python_version(),"system":platform.system(),"machine":platform.machine(),
            "packages":packages,"threadpools":libs,"threads":1}
def read_csv(path, member=None):
    if member and Path(path).suffix.lower()==".zip":
        with zipfile.ZipFile(path) as z: return list(csv.DictReader(io.StringIO(z.read(member).decode("utf-8-sig"))))
    with open(path,encoding="utf-8-sig",newline="") as f: return list(csv.DictReader(f))
def offline_panel(csv_path,map_path):
    mapping=read_csv(map_path); rows=read_csv(csv_path,"regional_panel_2021_2024.csv")
    by_region={x["region_id"]:x for x in mapping}
    aliases={x["rosstat_region"]:x["region_id"] for x in mapping}
    if len(by_region)!=85 or len(aliases)!=85: raise ValueError("Region mapping is not 85:85")
    data={}
    for x in rows:
        if int(x["year"])!=BASE_YEAR: continue
        r=aliases[x["region"]]
        if r in data: raise ValueError("Duplicate 2021 region")
        data[r]={key: (Decimal(x[key])*(1000 if key=="population_annual_mean_thousand" else 1) if x[key] else None) for key,*_ in FEATURES}
    if set(data)!=set(by_region): raise ValueError("Incomplete offline base year")
    return [{"region_id":r,"name":by_region[r]["region_name"],"territory":by_region[r]["territory_scope"],
             "eligible":r!="R033","cross":r!="R033","values":data[r]} for r in sorted(data)], {k:i for i,k in enumerate([
        "population_year_end_thousand","population_annual_mean_thousand","urban_share_pct","below_working_age_pct","above_working_age_pct",
        "cpi_dec_dec_pct","fixed_basket_rub","fixed_basket_relative_rf_pct","grp_per_capita_rub","land_area_km2_2021","density_land_2021_person_km2",
        "age_0_17_pct","age_65_plus_pct","cpi_annual_average_pct"],1)}
def verify_panel(panel):
    if len(panel)!=85 or [a["region_id"] for a in panel]!=[f"R{i:03}" for i in range(1,86)]: raise ValueError("Expected fixed 85 sorted regions")
    if {a["region_id"] for a in panel if a["territory"]=="excludes_autonomous_okrugs"}!={"R022","R063"}: raise ValueError("AO geography mismatch")
    if any(a["eligible"] or a["cross"] for a in panel if a["region_id"]=="R033"): raise ValueError("Sirius scope is unexpectedly allowed")
def transformed(panel,features):
    out=[]
    for a in panel:
        row=[]
        for key,_,transform,_,_ in features:
            v=a["values"][key]
            if v is None: row.append(np.nan); continue
            v=float(v)
            if not np.isfinite(v): raise ValueError(f"Nonfinite {a['region_id']} {key}")
            if transform=="ln" and v<=0: raise ValueError(f"Nonpositive log input {a['region_id']} {key}")
            if key.endswith("_pct") and (v<0 or (key!="fixed_basket_relative_rf_pct" and v>100) or (key=="fixed_basket_relative_rf_pct" and v<=0)): raise ValueError(f"Invalid percentage {a['region_id']} {key}")
            row.append(np.log(v) if transform=="ln" else v)
        out.append(row)
    return np.array(out,dtype=np.float64)
def scale(x, mode="robust"):
    if mode=="robust":
        center=np.median(x,axis=0); scale=np.quantile(x,.75,axis=0)-np.quantile(x,.25,axis=0)
    else:
        center=np.mean(x,axis=0); scale=np.std(x,axis=0,ddof=0)
    if np.any(scale<=0) or not np.isfinite(scale).all(): raise ValueError("Zero/nonfinite feature scale; review specification")
    return (x-center)/scale,center,scale
def ward(z,k):
    return AgglomerativeClustering(n_clusters=k,linkage="ward",metric="euclidean").fit_predict(z)
def stable_labels(labels, region_ids):
    # Deterministic numbers by lexicographically smallest member ID, not economic rank.
    order=sorted(set(labels),key=lambda q:min(r for r,l in zip(region_ids,labels) if l==q))
    return np.array([order.index(l)+1 for l in labels],dtype=int)
def stability(x,z,l,k):
    rng=np.random.default_rng(SEED)
    scores=[]; jaccard={int(c):[] for c in sorted(set(l))}
    for _ in range(REPEATS):
        ids=np.sort(rng.choice(len(z),size=int(np.ceil(.8*len(z))),replace=False))
        zz,_,_=scale(x[ids]); other=ward(zz,k)
        scores.append(adjusted_rand_score(l[ids],other))
        for c in jaccard:
            mask=l[ids]==c
            if mask.any():
                jaccard[c].append(max(float(np.sum(mask & (other==o))/np.sum(mask | (other==o))) for o in set(other)))
    return {"ari_mean":float(np.mean(scores)),"ari_p10":float(np.quantile(scores,.1)),
            "jaccard_mean_by_cluster":{str(k):float(np.mean(v)) if v else None for k,v in jaccard.items()}}
def metrics(x,z,l,eligible,k):
    counts=Counter(map(int,l)); ec={c:int(np.sum((l==c)&eligible)) for c in sorted(counts)}
    wss=sum(float(np.sum((z[l==c]-np.mean(z[l==c],axis=0))**2)) for c in counts)
    return {"k":k,"silhouette":float(silhouette_score(z,l)),"calinski_harabasz":float(calinski_harabasz_score(z,l)),
            "davies_bouldin":float(davies_bouldin_score(z,l)),"wss":wss,
            "sizes":{str(c):n for c,n in sorted(counts.items())},"eligible_sizes":{str(c):n for c,n in ec.items()},
            "min_eligible":min(ec.values()),**stability(x,z,l,k)}
def choose(candidates):
    pool=[v for v in candidates if v["min_eligible"]>=MIN_ELIGIBLE]
    rule="min_eligible>=6; silhouette within 0.02 of best; highest mean ARI; silhouette; lower k"
    if not pool:
        best=max(v["min_eligible"] for v in candidates);pool=[v for v in candidates if v["min_eligible"]==best]
        rule="fallback: largest minimum eligible size; silhouette within 0.02; highest mean ARI; silhouette; lower k"
    best=max(v["silhouette"] for v in pool)
    pool=[v for v in pool if v["silhouette"]>=best-.02]
    return max(pool,key=lambda v:(v["ari_mean"],v["silhouette"],-v["k"])),rule
def profile(x,z,l,eligible,features,ids):
    p=[]
    for c in sorted(set(l)):
        mask=l==c; center=z[mask].mean(axis=0); raw=x[mask].copy()
        for j,f in enumerate(features):
            if f[2]=="ln": raw[:,j]=np.exp(raw[:,j])
        med=np.median(raw,axis=0)
        high=sorted(range(len(features)),key=lambda j:(-center[j],j))[:2]
        low=sorted(range(len(features)),key=lambda j:(center[j],j))[:2]
        hi=[features[j][1] for j in high if center[j]>.1]; lo=[features[j][1] for j in low if center[j]<-.1]
        title=(("выше: "+", ".join(hi)) if hi else "без ярко выраженного повышения")+(("; ниже: "+", ".join(lo)) if lo else "")
        e=int(np.sum(mask&eligible)); desc=f"{title}; размер {int(mask.sum())}, пригодные для бюджетного эталона в 2021: {e}."
        if e<MIN_ELIGIBLE: desc+=" Малое число аналогов: только диагностический вывод."
        p.append({"cluster_no":int(c),"name":f"C{int(c):02} — {title}","description":desc,
                  "size":int(mask.sum()),"eligible_size":e,"median_original":med.tolist(),"centroid":center.tolist(),
                  "members":[r for r,m in zip(ids,mask) if m]})
    return p
def train(panel,catalog,model_code):
    features=FEATURES if model_code=="NCF" else FEATURES[:-1]
    full=transformed(panel,features); complete=np.isfinite(full).all(axis=1)
    if complete.sum()<30: raise ValueError("Fewer than 30 complete regions")
    x=full[complete]; z,center,iqr=scale(x); ids=[a["region_id"] for a,m in zip(panel,complete) if m]
    elig=np.array([a["eligible"] for a,m in zip(panel,complete) if m],dtype=bool)
    candidates=[]; labels={}
    for k in KS:
        l=stable_labels(ward(z,k),ids); labels[k]=l; candidates.append(metrics(x,z,l,elig,k))
    selected,rule=choose(candidates); k=selected["k"]; l=labels[k]
    # Supplementary checks at selected k, no additional model persisted.
    zz,_,_=scale(x,"zscore")
    block_counts=Counter(f[3] for f in features); weights=np.array([1/np.sqrt(block_counts[f[3]]) for f in features])
    corr=np.corrcoef(x,rowvar=False)
    sensitivity={"zscore_ari":float(adjusted_rand_score(l,ward(zz,k))),
        "equal_blocks_ari":float(adjusted_rand_score(l,ward(z*weights,k))),
        "kmeans_ari":float(adjusted_rand_score(l,KMeans(n_clusters=k,n_init=30,random_state=SEED,algorithm="lloyd").fit_predict(z))),
        "leave_one_feature_out_ari":{f[0]:float(adjusted_rand_score(l,ward(np.delete(z,j,axis=1),k))) for j,f in enumerate(features)},
        "correlations_over_085":[{"a":features[i][0],"b":features[j][0],"pearson":float(corr[i,j])} for i in range(len(features)) for j in range(i) if abs(corr[i,j])>.85]}
    clusters=profile(x,z,l,elig,features,ids); assigned={r:(int(c),v) for r,c,v in zip(ids,l,z)}
    centroid={c["cluster_no"]:np.array(c["centroid"]) for c in clusters}
    feature_rows=[{"feature_no":j+1,"indicator_id":catalog[f[0]],"source_field":f[0],"transform":f[2],"block":f[3],"label":f[1],"unit":f[4],"center":float(center[j]),"scale":float(iqr[j])} for j,f in enumerate(features)]
    assignments=[]; values=[]
    for a,row,is_complete in zip(panel,full,complete):
        r=a["region_id"]
        if is_complete:
            c,v=assigned[r]; assignments.append({"region_id":r,"cluster_no":c,"status":"assigned","distance":float(np.linalg.norm(v-centroid[c])),"reason":None if a["eligible"] else "Статистический профиль доступен; scope запрещает подтверждённое бюджетное сравнение"})
        else:
            c=None; v=None; assignments.append({"region_id":r,"cluster_no":None,"status":"excluded","distance":None,"reason":"Неполный набор признаков, без импутации"})
        for j,f in enumerate(features):
            present=np.isfinite(row[j])
            values.append({"region_id":r,"feature_no":j+1,"transformed":float(row[j]) if present else None,
                           "standardized":float(v[j]) if is_complete else None,
                           "status":"observed" if is_complete else "excluded" if present else "missing",
                           "reason":None if is_complete else "Неполный вектор; исключён из fit" if present else "NULL в DDS"})
    config={"model_code":model_code,"base_year":BASE_YEAR,"feature_spec_version":VERSION,
            "features":[{"source_field":f[0],"indicator_id":catalog[f[0]],"transform":f[2],"block":f[3],"weight":1} for f in features],
            "algorithm":"Ward","linkage":"ward","metric":"euclidean","scale":"median_iqr","k_candidates":list(KS),"seed":SEED,
            "stability_repeats":REPEATS,"subsample_fraction":.8,"min_eligible":MIN_ELIGIBLE,"silhouette_band":.02,
            "missing_policy":"complete_case_no_imputation","scope_policy":"Rosstat-only fit; DDS scope guard for budget benchmarks",
            "input_sha256":digest([{"id":a["region_id"],"territory":a["territory"],"structural":a["eligible"],"cross":a["cross"],"values":{f[0]:decimal_string(a["values"][f[0]]) for f in features}} for a in panel])}
    validation={"selection_rule":rule,"selected":selected,"candidates":candidates,"sensitivity":sensitivity,
                "assigned":int(complete.sum()),"excluded":int((~complete).sum()),"profiles":[{k:v for k,v in p.items() if k!="members"} for p in clusters]}
    return {"config":config,"features":feature_rows,"assignments":assignments,"values":values,"clusters":clusters,"validation":validation}
def fit_both(panel,catalog):
    verify_panel(panel)
    with threadpool_limits(limits=1):
        models=[train(panel,catalog,c) for c in ("NC","NCF")]
    a,b=[{r["region_id"]:r["cluster_no"] for r in m["assignments"] if r["status"]=="assigned"} for m in models]
    common=sorted(set(a)&set(b)); ari=float(adjusted_rand_score([a[r] for r in common],[b[r] for r in common]))
    for m in models:
        m["validation"]["nc_ncf_ari"]=ari
        m["validation"]["nc_ncf_common_n"]=len(common)
    return models
def report(models,panel,out,env):
    out=Path(out);out.mkdir(parents=True,exist_ok=True)
    names={a["region_id"]:a["name"] for a in panel}
    for m in models:
        tag=m["config"]["model_code"]; p=out/f"{tag}_model.json"
        p.write_text(canonical(m),encoding="utf-8")
        with (out/f"{tag}_assignments.csv").open("w",encoding="utf-8-sig",newline="") as f:
            w=csv.writer(f);w.writerow(["region_id","region_name","cluster_no","status","distance","reason"])
            for a in m["assignments"]: w.writerow([a["region_id"],names[a["region_id"]],a["cluster_no"],a["status"],a["distance"],a["reason"]])
        with (out/f"{tag}_k_diagnostics.csv").open("w",encoding="utf-8-sig",newline="") as f:
            fields=["k","silhouette","calinski_harabasz","davies_bouldin","wss","min_eligible","ari_mean","ari_p10","sizes","eligible_sizes","jaccard_mean_by_cluster"]
            w=csv.DictWriter(f,fieldnames=fields);w.writeheader()
            for a in m["validation"]["candidates"]: w.writerow({k:canonical(v) if isinstance(v,dict) else v for k,v in a.items()})
    (out/"environment.json").write_text(canonical(env)+"\n",encoding="utf-8")
    print("NC/NCF ARI:",models[0]["validation"]["nc_ncf_ari"])
    for m in models:
        s=m["validation"]["selected"]
        print(m["config"]["model_code"],"k",s["k"],"silhouette",round(s["silhouette"],4),"ARI",round(s["ari_mean"],4),"sizes",s["sizes"],"eligible",s["eligible_sizes"])

TABLES=("clustering_model","model_feature","cluster","region_cluster","model_feature_value","cluster_centroid")
def connect(envpath):
    import psycopg
    from dotenv import load_dotenv
    load_dotenv(envpath,override=False)
    params={"host":os.getenv("PGHOST","localhost"),"port":os.getenv("PGPORT","5432"),
            "dbname":os.getenv("PGDATABASE","budget_patterns"),"user":os.getenv("PGUSER","postgres")}
    if os.getenv("PGPASSWORD"): params["password"]=os.getenv("PGPASSWORD")
    else: params["password"]=getpass.getpass("PostgreSQL password: ")
    return psycopg.connect(**params,autocommit=True)
def database_panel(cur,run_id):
    cur.execute("SELECT status FROM dds.load_run WHERE run_id=%s",(run_id,))
    if cur.fetchone()!=("success",): raise ValueError("Explicit run_id must be successful")
    fields=[f[0] for f in FEATURES]
    cur.execute("SELECT source_field,indicator_id FROM dds.dim_indicator WHERE method_version='v1' AND source_field=ANY(%s)",(fields,))
    catalog=dict(cur.fetchall())
    if set(catalog)!=set(fields): raise ValueError("Missing or incompatible indicator catalog")
    cur.execute("""SELECT r.region_id,r.region_name,r.territory_scope,s.allow_structural,s.allow_cross_source
      FROM dds.dim_region r JOIN dds.scope_guard s USING(region_id) WHERE s.run_id=%s AND s.year=%s ORDER BY r.region_id""",(run_id,BASE_YEAR))
    panel=[{"region_id":r,"name":n,"territory":t,"eligible":e,"cross":c,"values":{}} for r,n,t,e,c in cur.fetchall()]
    byid={a["region_id"]:a for a in panel}
    cur.execute("""SELECT f.region_id,d.source_field,f.value,f.value_status
        FROM dds.fact_regional_indicator f JOIN dds.dim_indicator d USING(indicator_id)
        WHERE f.run_id=%s AND f.year=%s AND d.indicator_id=ANY(%s) ORDER BY f.region_id,d.source_field""",(run_id,BASE_YEAR,list(catalog.values())))
    for r,k,v,status in cur.fetchall():
        if r not in byid or k in byid[r]["values"] or (v is not None)!=(status=="reported"): raise ValueError("Fact/key/status mismatch")
        byid[r]["values"][k]=v
    if any(set(a["values"])!=set(fields) for a in panel): raise ValueError("Missing feature facts (NULL rows required)")
    cur.execute("""SELECT count(*) FROM dds.scope_guard WHERE run_id=%s AND region_id='R033' AND NOT allow_structural AND NOT allow_cross_source""",(run_id,))
    if cur.fetchone()[0]!=4: raise ValueError("Sirius scope mismatch across 2021–24")
    verify_panel(panel)
    return panel,catalog
def model_rows(model):
    m=model; rows={}
    rows["model_feature"]=[(f["feature_no"],f["indicator_id"],f["transform"],{"source_field":f["source_field"],"block":f["block"],"weight":1,"unit":f["unit"]},"median_iqr",num(f["center"]),num(f["scale"])) for f in m["features"]]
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
    metadata=(artifact_sha,params,m["validation"],cfg["model_code"],BASE_YEAR,"Ward",SEED,cfg["missing_policy"],VERSION)
    if existing:
        if existing[1:]!=metadata: raise ValueError("Idempotency mismatch: existing artifact/config/metadata differs")
        verify_persisted(cur,existing[0],m)
        print("SKIPPED",cfg["model_code"],"model_id",existing[0])
        return existing[0],"SKIPPED"
    cur.execute("""INSERT INTO dds.clustering_model
        (run_id,base_year,model_code,algorithm,algorithm_params,random_seed,missing_policy,feature_spec_version,
         code_commit,environment_sha256,model_config_sha256,trained_at,model_status,validation_metrics,model_artifact_sha256)
        VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,clock_timestamp(),'building',%s,%s) RETURNING model_id""",
        (run_id,BASE_YEAR,cfg["model_code"],"Ward",Jsonb(params),SEED,cfg["missing_policy"],VERSION,code,env_sha,config_sha,Jsonb(m["validation"]),artifact_sha))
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
def fingerprint(cur):
    result={}
    for t in TABLES:
        cur.execute(f"""SELECT count(*),encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') FROM dds.{t} x""")
        result[t]=cur.fetchone()
    return result
def validate_memory(models,panel):
    ids={a["region_id"] for a in panel}
    for m in models:
        fs=m["features"]; cs=m["clusters"]; a=m["assignments"]; v=m["values"]; n=len(fs)
        assert n==(6 if m["config"]["model_code"]=="NC" else 7)
        assert len(a)==85 and {r["region_id"] for r in a}==ids
        assert len(v)==85*n and len({(r["region_id"],r["feature_no"]) for r in v})==85*n
        assert sum(c["size"] for c in cs)==m["validation"]["assigned"]
        byid={r["region_id"]:r for r in a}; assert sum(r["status"]=="assigned" for r in a)==m["validation"]["assigned"]
        for c in cs:
            matrix=np.array([[r["standardized"] for r in v if r["region_id"]==rid] for rid in c["members"]])
            assert np.allclose(matrix.mean(axis=0),c["centroid"],atol=1e-12)
            for rid,row in zip(c["members"],matrix): assert np.isclose(np.linalg.norm(row-c["centroid"]),byid[rid]["distance"])
        assert len(m["validation"]["candidates"])==6 and len(cs)==m["validation"]["selected"]["k"]
        assert all(r["status"]!="observed" or (r["transformed"] is not None and r["standardized"] is not None) for r in v)
        assert all(f["scale"]>0 for f in fs)
        assert all(r["status"]!="excluded" or r["cluster_no"] is None for r in a)
        # Reconstruct each transformed and scaled coordinate from the actual feature facts.
        p_byid={r["region_id"]:r for r in panel}
        for row in v:
            f=fs[row["feature_no"]-1]; raw=p_byid[row["region_id"]]["values"][f["source_field"]]
            if raw is None: assert row["transformed"] is None and row["status"]=="missing";continue
            val=float(raw) if f["transform"]=="identity" else np.log(float(raw))
            assert np.isclose(val,row["transformed"])
            if row["status"]=="observed": assert np.isclose((val-f["center"])/f["scale"],row["standardized"])
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run-id",type=int,help="Explicit successful DDS run ID for local DB mode")
    parser.add_argument("--env",default=".env",help="Path to existing local .env; no password is logged")
    parser.add_argument("--out",required=True)
    parser.add_argument("--offline-csv",help="Prepared regional panel CSV or its zip; audit only")
    parser.add_argument("--region-map",help="Approved ODS mapping CSV for offline audit")
    parser.add_argument("--verify-repeat",action="store_true",help="Require both models already fitted; compare all 6 table fingerprints before/after")
    args=parser.parse_args()
    with threadpool_limits(limits=1):
        env=environment()
        if args.offline_csv:
            if not args.region_map or args.run_id or args.verify_repeat: parser.error("Offline mode requires mapping and no run-id/repeat")
            panel,catalog=offline_panel(args.offline_csv,args.region_map)
            models=fit_both(panel,catalog);validate_memory(models,panel)
            report(models,panel,args.out,env)
            print("OFFLINE PASS: no database writes")
            return
        if not args.run_id or args.region_map: parser.error("DB mode requires positive --run-id and no region-map")
        with connect(args.env) as conn:
            with conn.transaction():
                with conn.cursor() as cur:
                    cur.execute("SELECT pg_advisory_xact_lock(182026,3)")
                    panel,catalog=database_panel(cur,args.run_id)
                    models=fit_both(panel,catalog);validate_memory(models,panel)
                    before=fingerprint(cur) if args.verify_repeat else None
                    outcomes=[save_model(cur,args.run_id,m,env) for m in models]
                    if args.verify_repeat:
                        after=fingerprint(cur)
                        if before!=after or any(s!="SKIPPED" for _,s in outcomes): raise ValueError("Idempotency failed: rollback all changes")
                        for t in TABLES: print("PASS idempotency",t,after[t][0])
            print("COMMIT",outcomes)
        report(models,panel,args.out,env)
        # DB is authority; rerun if writing report fails after commit.
        Path(args.out,"database_models.json").write_text(canonical({"run_id":args.run_id,"outcomes":outcomes,"code_sha256":code_sha(),"environment_sha256":digest(env)})+"\n",encoding="utf-8")
if __name__=="__main__":
    main()
