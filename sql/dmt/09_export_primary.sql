-- Read-only. Run each SELECT separately in pgAdmin and export as CSV.
-- Current implementation/default code tag only; do not mix historical versions.
WITH active AS (
 SELECT analysis_run_id FROM dmt.analysis_run
 WHERE status='success' AND model_id IN(1,2) AND method_version='two-level-v1'
 AND code_commit=encode(sha256(convert_to(pg_get_functiondef('dmt.apply_analysis(bigint,bigint,integer,numeric,numeric,text)'::regprocedure)||'dmt-v1-20261221','UTF8')),'hex')
 AND (params->>'k')::int=5 AND (params->>'radius_quantile')::numeric=.9 AND (params->>'threshold_pct')::numeric=15 AND (params->>'reference_model_id')::bigint=1
)
SELECT s.model_code AS model,s.region_id,s.year,s.section_code,s.metric_id,s.signal_type,
 CASE WHEN s.decision='signal' AND s.relative_delta_pct>0 THEN 'above' WHEN s.decision='signal' AND s.relative_delta_pct<0 THEN 'below' ELSE s.decision END AS direction,
 s.relative_delta_pct,s.baseline_value,s.baseline_count
FROM dmt.v_all_signals s JOIN active USING(analysis_run_id)
ORDER BY 1,2,3,4,5,6;
-- Export as primary_signals.csv, then clear selection and run next query separately.
WITH active AS (
 SELECT analysis_run_id FROM dmt.analysis_run
 WHERE status='success' AND model_id IN(1,2) AND method_version='two-level-v1'
 AND code_commit=encode(sha256(convert_to(pg_get_functiondef('dmt.apply_analysis(bigint,bigint,integer,numeric,numeric,text)'::regprocedure)||'dmt-v1-20261221','UTF8')),'hex')
 AND (params->>'k')::int=5 AND (params->>'radius_quantile')::numeric=.9 AND (params->>'threshold_pct')::numeric=15 AND (params->>'reference_model_id')::bigint=1
)
SELECT m.model_code AS model,o.region_id,o.year,o.section_code,o.metric_id,b.region_id AS peer_id,
 r.peer_rank AS rank,r.peer_distance AS native_distance,r.reference_distance AS common_distance
FROM active a JOIN dmt.metric_observation o USING(analysis_run_id)
JOIN dmt.analysis_run ar USING(analysis_run_id) JOIN dds.clustering_model m USING(model_id)
JOIN dmt.signal_reference_member r USING(observation_id)
JOIN dmt.metric_observation b ON b.observation_id=r.reference_observation_id
WHERE r.signal_type='structural' ORDER BY 1,2,3,4,5,7;
-- Export as primary_references.csv.
