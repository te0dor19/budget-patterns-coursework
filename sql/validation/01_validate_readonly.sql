-- PostgreSQL 18 / pgAdmin. Replace both 0 IDs before F5.
-- Only SELECTs, transaction READ ONLY; no layer or model writes.
BEGIN READ ONLY;
SET LOCAL budget_validation.nc_id = '3';
SET LOCAL budget_validation.ncf_id = '4';
DO $$
DECLARE n bigint := current_setting('budget_validation.nc_id')::bigint;
        f bigint := current_setting('budget_validation.ncf_id')::bigint;
BEGIN
 IF NOT EXISTS (
   SELECT 1 FROM dmt.analysis_run a JOIN dmt.analysis_run b ON b.analysis_run_id=f
   JOIN dds.clustering_model x ON x.model_id=a.model_id JOIN dds.clustering_model y ON y.model_id=b.model_id
   WHERE a.analysis_run_id=n AND a.status='success' AND b.status='success' AND x.model_code='NC' AND y.model_code='NCF'
   AND x.run_id=y.run_id AND x.code_commit=y.code_commit AND x.environment_sha256=y.environment_sha256
   AND a.params=b.params AND (a.params->>'k')::int=5 AND (a.params->>'radius_quantile')::numeric=.9 AND (a.params->>'threshold_pct')::numeric=15
   AND (a.params->>'reference_model_id')::bigint=x.model_id
 ) THEN RAISE EXCEPTION 'Choose matching successful primary NC/NCF analysis_run_id'; END IF;
END $$;
-- Directional intersections; not_evaluable and diagnostic do not become no_signal.
WITH s AS (
 SELECT *, CASE WHEN decision='signal' AND relative_delta_pct>0 THEN 'above'
 WHEN decision='signal' AND relative_delta_pct<0 THEN 'below' ELSE decision END direction
 FROM dmt.v_all_signals WHERE analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)
), p AS (
 SELECT n.signal_type,n.region_id,n.year,n.section_code,n.metric_code,n.direction nc,f.direction ncf
 FROM s n JOIN s f USING(region_id,year,budget_type_id,section_code,metric_id,signal_type)
 WHERE n.model_code='NC' AND f.model_code='NCF'
), a AS (SELECT *, nc IN ('above','below','no_signal') AND ncf IN ('above','below','no_signal') both_eval FROM p)
SELECT signal_type,metric_code,section_code,year,count(*) total,
 count(*) FILTER(WHERE both_eval) both_evaluable,
 count(*) FILTER(WHERE both_eval AND nc=ncf AND nc IN ('above','below')) same_direction,
 count(*) FILTER(WHERE both_eval AND nc<>ncf AND nc IN ('above','below') AND ncf IN ('above','below')) opposite_direction,
 count(*) FILTER(WHERE both_eval AND nc IN ('above','below') AND ncf='no_signal') nc_only_signal,
 count(*) FILTER(WHERE both_eval AND ncf IN ('above','below') AND nc='no_signal') ncf_only_signal,
 count(*) FILTER(WHERE both_eval AND nc='no_signal' AND ncf='no_signal') both_no_signal,
 count(*) FILTER(WHERE both_eval AND nc=ncf AND nc IN ('above','below'))::numeric /
 NULLIF(count(*) FILTER(WHERE both_eval AND (nc IN ('above','below') OR ncf IN ('above','below'))),0) directional_jaccard
FROM a GROUP BY GROUPING SETS ((signal_type),(signal_type,metric_code),(signal_type,section_code,year,metric_code))
ORDER BY signal_type,metric_code,section_code,year;
-- Signal rate per metric/section/year, denominator only evaluable.
SELECT model_code,signal_type,year,section_code,metric_code,
 count(*) FILTER(WHERE decision IN ('signal','no_signal')) evaluable,
 count(*) FILTER(WHERE decision='signal' AND relative_delta_pct>0) above,
 count(*) FILTER(WHERE decision='signal' AND relative_delta_pct<0) below,
 count(*) FILTER(WHERE decision='not_evaluable') not_evaluable,
 count(*) FILTER(WHERE decision='diagnostic') diagnostic,
 count(*) FILTER(WHERE decision='signal')::numeric/NULLIF(count(*) FILTER(WHERE decision IN ('signal','no_signal')),0) signal_rate
FROM dmt.v_all_signals WHERE analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)
GROUP BY 1,2,3,4,5 ORDER BY 1,2,3,4,5;
-- Consecutive years. Gaps and NA are not no_signal; unchanged direction required.
WITH s AS (SELECT *,CASE WHEN decision='signal' THEN sign(relative_delta_pct) WHEN decision='no_signal' THEN 0 END direction
 FROM dmt.v_all_signals WHERE analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 p AS (SELECT s.*,p.direction previous_direction FROM s JOIN s p ON (s.analysis_run_id,s.region_id,s.budget_type_id,s.section_code,s.metric_id,s.signal_type,s.year-1)
 =(p.analysis_run_id,p.region_id,p.budget_type_id,p.section_code,p.metric_id,p.signal_type,p.year))
SELECT model_code,signal_type,section_code,metric_code,
 count(*) FILTER(WHERE direction IS NOT NULL AND previous_direction IS NOT NULL) evaluable_adjacent_pairs,
 count(*) FILTER(WHERE direction=previous_direction AND direction<>0) same_direction_adjacent,
 count(*) FILTER(WHERE direction=-previous_direction AND direction<>0) opposite_adjacent
FROM p GROUP BY 1,2,3,4 ORDER BY 1,2,3,4;
-- Actual peer distance summary; partial references distinguished.
WITH p AS (SELECT v.model_code,v.observation_id,v.baseline_count,
 avg(r.reference_distance) mean_distance,max(r.reference_distance) max_distance
 FROM dmt.v_structural_signals v JOIN dmt.signal_reference_member r USING(observation_id,signal_type)
 WHERE v.analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)
 GROUP BY 1,2,3)
SELECT model_code,baseline_count,count(*) observations,percentile_cont(.5) WITHIN GROUP(ORDER BY mean_distance) median_mean_distance,max(max_distance) max_distance FROM p GROUP BY 1,2 ORDER BY 1,2;
-- Cluster profiles on the original feature scale.
WITH m AS (SELECT model_id FROM dmt.analysis_run WHERE analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 x AS (SELECT v.model_id,a.cluster_no,f.feature_no,f.transform_code,
 CASE WHEN f.transform_code='ln' THEN exp(v.transformed_value) ELSE v.transformed_value END raw_value
 FROM dds.model_feature_value v JOIN m USING(model_id) JOIN dds.model_feature f USING(model_id,feature_no)
 JOIN dds.region_cluster a USING(model_id,region_id) WHERE v.value_status='observed')
SELECT model_id,cluster_no,feature_no,transform_code,count(*) n,avg(raw_value) mean,
 percentile_cont(.25) WITHIN GROUP(ORDER BY raw_value) q25,
 percentile_cont(.5) WITHIN GROUP(ORDER BY raw_value) median,
 percentile_cont(.75) WITHIN GROUP(ORDER BY raw_value) q75
FROM x GROUP BY 1,2,3,4 ORDER BY 1,2,3;
-- Individual silhouette on weighted standardized coordinates, all 85 assignments.
WITH m AS (SELECT model_id FROM dmt.analysis_run WHERE analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 d AS (SELECT x.model_id,x.region_id,y.region_id peer,sqrt(sum(power(x.standardized_value-y.standardized_value,2))) distance
 FROM dds.model_feature_value x JOIN dds.model_feature_value y USING(model_id,feature_no) JOIN m USING(model_id)
 WHERE x.region_id<>y.region_id AND x.value_status='observed' AND y.value_status='observed'
 GROUP BY 1,2,3),
 c AS (SELECT d.model_id,d.region_id,x.cluster_no,y.cluster_no peer_cluster,avg(d.distance) avg_distance FROM d
 JOIN dds.region_cluster x ON (x.model_id,x.region_id)=(d.model_id,d.region_id)
 JOIN dds.region_cluster y ON (y.model_id,y.region_id)=(d.model_id,d.peer)
 GROUP BY 1,2,3,4),
 ab AS (SELECT model_id,region_id,cluster_no,max(avg_distance) FILTER(WHERE cluster_no=peer_cluster) a,min(avg_distance) FILTER(WHERE cluster_no<>peer_cluster) b FROM c GROUP BY 1,2,3)
SELECT model_id,region_id,cluster_no,CASE WHEN a IS NULL OR greatest(a,b)=0 THEN 0 ELSE (b-a)/greatest(a,b) END silhouette FROM ab ORDER BY 1,2;
-- Pairwise model sensitivity: read existing scenario runs; do not generate or combine versions.
SELECT v.analysis_run_id,v.model_code,v.params->>'k' k,v.params->>'radius_quantile' q,v.params->>'threshold_pct' threshold,v.signal_type,v.metric_code,
 count(*) FILTER(WHERE v.decision='signal' AND v.relative_delta_pct>0) above,
 count(*) FILTER(WHERE v.decision='signal' AND v.relative_delta_pct<0) below,
 count(*) FILTER(WHERE v.decision IN ('signal','no_signal')) evaluable
FROM dmt.v_all_signals v JOIN dmt.analysis_run a USING(analysis_run_id) JOIN dmt.analysis_run anchor ON anchor.analysis_run_id=current_setting('budget_validation.nc_id')::bigint
WHERE a.code_commit=anchor.code_commit AND a.method_version=anchor.method_version AND a.params->>'reference_model_id'=anchor.params->>'reference_model_id'
GROUP BY 1,2,3,4,5,6,7 ORDER BY 1,6,7;
COMMIT;
