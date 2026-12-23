BEGIN;
CREATE OR REPLACE FUNCTION dmt.apply_analysis(p_model bigint,p_reference bigint,p_k integer DEFAULT 5,p_q numeric DEFAULT .9,p_threshold numeric DEFAULT 15,p_code text DEFAULT 'dmt-v1-20261221')
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_run bigint; v_existing bigint; v_id bigint; v_radius numeric; v_params jsonb; v_hash text; v_code text; v_n integer; v_nr integer; v_start timestamptz := clock_timestamp(); v_step timestamptz; v_rows bigint;
BEGIN
 PERFORM pg_advisory_xact_lock(182026,4);
 IF p_model IS NULL OR p_reference IS NULL OR p_k IS NULL OR p_q IS NULL OR p_threshold IS NULL OR p_code IS NULL OR p_k NOT IN (5,7,10) OR p_q NOT IN (.8,.9,.95) OR p_threshold NOT IN (5,10,15,20) THEN RAISE EXCEPTION 'Invalid parameters'; END IF;
 SELECT m.run_id INTO STRICT v_run FROM dds.clustering_model m JOIN dds.load_run r USING(run_id)
 WHERE m.model_id=p_model AND m.model_status='fitted' AND r.status='success' AND m.feature_spec_version='approved-two-level-v1';
 SELECT (algorithm_params->'config'->'peer_radius'->>trim_scale(p_q)::text)::numeric INTO STRICT v_radius
 FROM dds.clustering_model WHERE model_id=p_reference AND run_id=v_run AND model_code='NC' AND algorithm='K-means' AND feature_spec_version='approved-two-level-v1' AND model_status='fitted';
 IF NOT EXISTS(SELECT 1 FROM dds.clustering_model a JOIN dds.clustering_model b ON (a.run_id,a.code_commit,a.environment_sha256)=(b.run_id,b.code_commit,b.environment_sha256) WHERE a.model_id=p_model AND b.model_id=p_reference) THEN RAISE EXCEPTION 'Models must share code/environment/slice'; END IF;
 IF v_radius IS NULL OR v_radius<=0 THEN RAISE EXCEPTION 'Missing common reference radius'; END IF;
 SELECT count(*) INTO v_n FROM dds.model_feature WHERE model_id=p_model;
 SELECT count(*) INTO v_nr FROM dds.model_feature WHERE model_id=p_reference;
 IF v_n NOT IN (6,7) OR v_nr<>6 THEN RAISE EXCEPTION 'Feature contract mismatch'; END IF;
 -- Fingerprint actual function body + caller tag, rather than a mutable external label.
 v_code:=encode(sha256(convert_to(pg_get_functiondef('dmt.apply_analysis(bigint,bigint,integer,numeric,numeric,text)'::regprocedure)||p_code,'UTF8')),'hex');
 v_params:=jsonb_build_object('reference_model_id',p_reference,'k',p_k,'radius_quantile',p_q,'radius',v_radius,'threshold_pct',p_threshold,'baseline','median','rank','native_distance_then_region_id','scope','structural+cross_source, current year; temporal_prev; cross_source both for percapita','missing','no imputation or fallback','real','method_unapproved','robust_score','diagnostic MAD, not gating','money','nominal only','base_year',2021);
 v_hash:=encode(sha256(convert_to(v_params::text,'UTF8')),'hex');
 SELECT analysis_run_id INTO v_existing FROM dmt.analysis_run WHERE model_id=p_model AND method_version='two-level-v1' AND code_commit=v_code AND params_sha256=v_hash AND status='success';
 IF FOUND THEN RAISE NOTICE 'DMT model=% SKIPPED run=% elapsed=%',p_model,v_existing,clock_timestamp()-v_start; RETURN v_existing; END IF;
 RAISE NOTICE 'DMT model=% k=% q=% threshold=% begin',p_model,p_k,p_q,p_threshold;
 v_step:=clock_timestamp();
 INSERT INTO dmt.analysis_run(model_id,method_version,code_commit,params,params_sha256,status) VALUES(p_model,'two-level-v1',v_code,v_params,v_hash,'building') RETURNING analysis_run_id INTO v_id;

 INSERT INTO dmt.metric_observation(analysis_run_id,region_id,year,budget_type_id,section_code,metric_id,metric_value,metric_status,reason)
 WITH budget AS MATERIALIZED (SELECT * FROM dds.fact_budget_expense WHERE run_id=v_run),
 scope AS MATERIALIZED (SELECT * FROM dds.scope_guard WHERE run_id=v_run),
 population AS MATERIALIZED (SELECT * FROM dds.fact_regional_indicator WHERE run_id=v_run AND indicator_id=2)
 SELECT v_id,f.region_id,f.year,f.budget_type_id,f.section_code,m.metric_id,
 CASE WHEN q.status='computed' THEN CASE m.metric_id WHEN 1 THEN f.executed_rub WHEN 2 THEN 100*f.executed_rub/NULLIF(t.executed_rub,0)
 WHEN 3 THEN f.executed_rub/NULLIF(p.value,0) WHEN 5 THEN 100*f.executed_rub/NULLIF(f.approved_rub,0) END END,
 q.status,CASE WHEN q.status<>'computed' THEN q.status||CASE WHEN m.metric_id=4 THEN ': no approved annual CPI chain' ELSE ': execution or denominator / territory' END END
 FROM budget f JOIN budget t ON (f.run_id,f.region_id,f.year,f.budget_type_id)=(t.run_id,t.region_id,t.year,t.budget_type_id) AND t.section_code='TOTAL'
 JOIN scope g ON (g.run_id,g.region_id,g.year)=(f.run_id,f.region_id,f.year)
 LEFT JOIN population p ON (p.run_id,p.region_id,p.year)=(f.run_id,f.region_id,f.year)
 CROSS JOIN dmt.dim_metric m
 CROSS JOIN LATERAL (SELECT CASE WHEN m.metric_id=4 THEN 'method_unapproved'
 WHEN m.metric_id=3 AND NOT g.allow_cross_source THEN 'scope_blocked'
 WHEN f.executed_rub IS NULL OR (m.metric_id=2 AND t.executed_rub IS NULL) OR (m.metric_id=3 AND p.value IS NULL) OR (m.metric_id=5 AND f.approved_rub IS NULL) THEN 'missing_input'
 WHEN (m.metric_id=2 AND t.executed_rub<=0) OR (m.metric_id=3 AND p.value<=0) OR (m.metric_id=5 AND f.approved_rub<=0) THEN 'zero_denominator' ELSE 'computed' END AS status) q
 WHERE f.run_id=v_run AND f.section_code<>'TOTAL' AND m.metric_version='v1';
 IF (SELECT count(*) FROM dmt.metric_observation WHERE analysis_run_id=v_id)<>23800 THEN RAISE EXCEPTION 'Unexpected metric grain'; END IF;
 RAISE NOTICE 'DMT run=% metrics 23800 elapsed=%',v_id,clock_timestamp()-v_step;
 v_step:=clock_timestamp();
 -- Isolate current snapshot: no global scans across previous analysis runs. Temp statistics
 -- are collected immediately (autovacuum does not analyze temp tables).
 CREATE TEMP TABLE tmp_dmt_scope ON COMMIT DROP AS
 SELECT region_id,year,allow_structural,allow_cross_source,allow_temporal FROM dds.scope_guard WHERE run_id=v_run;
 CREATE UNIQUE INDEX ON tmp_dmt_scope(region_id,year);
 ANALYZE tmp_dmt_scope;
 CREATE TEMP TABLE tmp_dmt_obs ON COMMIT DROP AS
 SELECT o.* FROM dmt.metric_observation o WHERE o.analysis_run_id=v_id;
 CREATE UNIQUE INDEX ON tmp_dmt_obs(region_id,year,budget_type_id,section_code,metric_id);
 CREATE UNIQUE INDEX ON tmp_dmt_obs(observation_id);
 ANALYZE tmp_dmt_obs;
 RAISE NOTICE 'DMT run=% scoped temp data elapsed=%',v_id,clock_timestamp()-v_step;
 v_step:=clock_timestamp();
 -- Candidate matrix: native distance sorts, common NC distance caps; complete vectors only.
 CREATE TEMP TABLE tmp_dmt_pairs ON COMMIT DROP AS
 WITH native AS (SELECT a.region_id target,b.region_id peer,sqrt(sum(power(a.standardized_value-b.standardized_value,2))) dist
 FROM dds.model_feature_value a JOIN dds.model_feature_value b USING(model_id,feature_no)
 JOIN dds.region_cluster ca ON (ca.model_id,ca.region_id)=(a.model_id,a.region_id)
 JOIN dds.region_cluster cb ON (cb.model_id,cb.region_id)=(b.model_id,b.region_id)
 WHERE a.model_id=p_model AND a.region_id<>b.region_id AND ca.cluster_no=cb.cluster_no AND a.value_status='observed' AND b.value_status='observed'
 GROUP BY a.region_id,b.region_id HAVING count(*)=v_n),
 common AS (SELECT a.region_id target,b.region_id peer,sqrt(sum(power(a.standardized_value-b.standardized_value,2))) dist
 FROM dds.model_feature_value a JOIN dds.model_feature_value b USING(model_id,feature_no)
 WHERE a.model_id=p_reference AND a.region_id<>b.region_id AND a.value_status='observed' AND b.value_status='observed'
 GROUP BY a.region_id,b.region_id HAVING count(*)=v_nr)
 SELECT n.target,n.peer,n.dist,c.dist common_dist FROM native n JOIN common c USING(target,peer) WHERE c.dist<=v_radius;
 CREATE UNIQUE INDEX ON tmp_dmt_pairs(target,peer);
 ANALYZE tmp_dmt_pairs;
 SELECT count(*) INTO v_rows FROM tmp_dmt_pairs;
 RAISE NOTICE 'DMT run=% regional pairs=% elapsed=%',v_id,v_rows,clock_timestamp()-v_step;
 v_step:=clock_timestamp();
 CREATE TEMP TABLE tmp_dmt_ref ON COMMIT DROP AS
 SELECT * FROM (SELECT o.observation_id,b.observation_id reference_id,
 row_number() OVER(PARTITION BY o.observation_id ORDER BY p.dist,b.region_id COLLATE "C")::smallint peer_rank,p.dist,p.common_dist,b.metric_value
 FROM tmp_dmt_obs o JOIN tmp_dmt_pairs p ON p.target=o.region_id
 JOIN tmp_dmt_obs b ON b.analysis_run_id=o.analysis_run_id AND b.region_id=p.peer AND (b.year,b.budget_type_id,b.section_code,b.metric_id)=(o.year,o.budget_type_id,o.section_code,o.metric_id)
 JOIN tmp_dmt_scope g ON (g.region_id,g.year)=(o.region_id,o.year)
 JOIN tmp_dmt_scope h ON (h.region_id,h.year)=(b.region_id,b.year)
 WHERE o.analysis_run_id=v_id AND o.metric_status='computed' AND b.metric_status='computed' AND g.allow_structural AND g.allow_cross_source AND h.allow_structural AND h.allow_cross_source) x WHERE peer_rank<=p_k;
 CREATE INDEX ON tmp_dmt_ref(observation_id);
 ANALYZE tmp_dmt_ref;
 SELECT count(*) INTO v_rows FROM tmp_dmt_ref;
 RAISE NOTICE 'DMT run=% structural references=% elapsed=%',v_id,v_rows,clock_timestamp()-v_step;
 v_step:=clock_timestamp();
 -- Partial lists retained for diagnostics, never become a valid baseline.
 WITH med AS (SELECT observation_id,count(*)::integer n,percentile_cont(.5) WITHIN GROUP(ORDER BY metric_value)::numeric median FROM tmp_dmt_ref GROUP BY observation_id),
 mad AS (SELECT r.observation_id,percentile_cont(.5) WITHIN GROUP(ORDER BY abs(r.metric_value-m.median))::numeric mad FROM tmp_dmt_ref r JOIN med m USING(observation_id) GROUP BY r.observation_id),
 calc AS (SELECT o.*,coalesce(m.n,0) n,CASE WHEN m.n=p_k THEN m.median END b,md.mad,g.allow_structural,g.allow_cross_source
 FROM tmp_dmt_obs o JOIN tmp_dmt_scope g ON (g.region_id,g.year)=(o.region_id,o.year)
 LEFT JOIN med m USING(observation_id) LEFT JOIN mad md USING(observation_id) WHERE o.analysis_run_id=v_id),
 delta AS (SELECT *,metric_value-b d,CASE WHEN b>0 THEN 100*(metric_value/b-1) END rel FROM calc)
 INSERT INTO dmt.signal_result SELECT observation_id,'structural',b,n,d,rel,CASE WHEN metric_id=1 THEN d END,
 CASE WHEN mad>0 AND b IS NOT NULL THEN .67448975*d/mad END,
 CASE WHEN metric_status<>'computed' OR NOT allow_structural OR NOT allow_cross_source OR n<p_k THEN 'not_evaluable'
 WHEN b<=0 THEN 'diagnostic' WHEN abs(rel)>=p_threshold THEN 'signal' ELSE 'no_signal' END,
 CASE WHEN metric_status<>'computed' THEN metric_status WHEN NOT allow_structural OR NOT allow_cross_source THEN 'scope_blocked'
 WHEN n<p_k THEN 'insufficient_peers' WHEN b<=0 THEN 'nonpositive_baseline' WHEN mad=0 THEN 'zero_MAD; relative criterion only' END FROM delta;
 INSERT INTO dmt.signal_reference_member SELECT observation_id,'structural',reference_id,peer_rank,dist,common_dist FROM tmp_dmt_ref;
 RAISE NOTICE 'DMT run=% structural results elapsed=%',v_id,clock_timestamp()-v_step;
 v_step:=clock_timestamp();

 WITH t AS (SELECT o.*,b.observation_id prev_id,b.metric_value prev_value,
 CASE WHEN o.metric_status='computed' AND b.metric_status='computed' AND g.allow_temporal AND (o.metric_id<>3 OR (g.allow_cross_source AND h.allow_cross_source)) THEN true ELSE false END ok,
 g.allow_temporal FROM tmp_dmt_obs o
 LEFT JOIN tmp_dmt_obs b ON b.analysis_run_id=o.analysis_run_id AND (b.region_id,b.year,b.budget_type_id,b.section_code,b.metric_id)=(o.region_id,o.year-1,o.budget_type_id,o.section_code,o.metric_id)
 JOIN tmp_dmt_scope g ON (g.region_id,g.year)=(o.region_id,o.year)
 LEFT JOIN tmp_dmt_scope h ON (h.region_id,h.year)=(o.region_id,o.year-1)
 WHERE o.analysis_run_id=v_id),
 d AS (SELECT *,CASE WHEN ok THEN prev_value END base,CASE WHEN ok THEN metric_value-prev_value END diff,CASE WHEN ok AND prev_value>0 THEN 100*(metric_value/prev_value-1) END rel FROM t)
 INSERT INTO dmt.signal_result SELECT observation_id,'temporal',base,CASE WHEN ok THEN 1 ELSE 0 END,diff,rel,CASE WHEN metric_id=1 THEN diff END,NULL,
 CASE WHEN NOT ok THEN 'not_evaluable' WHEN base<=0 THEN 'diagnostic' WHEN abs(rel)>=p_threshold THEN 'signal' ELSE 'no_signal' END,
 CASE WHEN NOT ok THEN CASE WHEN year=2021 THEN 'no_previous_year' WHEN NOT allow_temporal THEN 'scope_blocked' ELSE 'missing_or_incompatible_metric' END WHEN base<=0 THEN 'nonpositive_baseline' END FROM d;
 INSERT INTO dmt.signal_reference_member(observation_id,signal_type,reference_observation_id)
 SELECT o.observation_id,'temporal',b.observation_id FROM tmp_dmt_obs o JOIN dmt.signal_result s ON s.observation_id=o.observation_id AND s.signal_type='temporal' AND s.baseline_count=1
 JOIN tmp_dmt_obs b ON b.analysis_run_id=o.analysis_run_id AND (b.region_id,b.year,b.budget_type_id,b.section_code,b.metric_id)=(o.region_id,o.year-1,o.budget_type_id,o.section_code,o.metric_id)
 WHERE o.analysis_run_id=v_id;
 RAISE NOTICE 'DMT run=% temporal results elapsed=%',v_id,clock_timestamp()-v_step;
 v_step:=clock_timestamp();
 IF (SELECT count(*) FROM dmt.signal_result s JOIN tmp_dmt_obs o USING(observation_id))<>47600 THEN RAISE EXCEPTION 'Unexpected signal grain'; END IF;
 UPDATE dmt.analysis_run SET status='success',finished_at=clock_timestamp() WHERE analysis_run_id=v_id;
 DROP TABLE tmp_dmt_ref; DROP TABLE tmp_dmt_pairs; DROP TABLE tmp_dmt_obs; DROP TABLE tmp_dmt_scope;
 RAISE NOTICE 'DMT run=% finalization=% total=%',v_id,clock_timestamp()-v_step,clock_timestamp()-v_start;
 RETURN v_id;
END $$;
COMMIT;
