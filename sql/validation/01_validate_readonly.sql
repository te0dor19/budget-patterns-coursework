-- PostgreSQL 18 / pgAdmin. NC=3, NCF=4 for the accepted local DB.
-- All statements READ ONLY; no temporary or persistent DDL; no DMT regeneration.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '120s';
SET LOCAL lock_timeout = '10s';
SET LOCAL client_min_messages = notice;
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
   AND a.code_commit=b.code_commit AND a.method_version=b.method_version AND a.params=b.params AND (a.params->>'k')::int=5 AND (a.params->>'radius_quantile')::numeric=.9 AND (a.params->>'threshold_pct')::numeric=15
   AND (a.params->>'reference_model_id')::bigint=x.model_id
 ) THEN RAISE EXCEPTION 'Choose matching successful primary NC/NCF analysis_run_id'; END IF;
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START visibility_guard';
END $$;
-- Validate the exact visibility contract of v_expense_metrics on distinct DDS keys.
-- FK dimensions and unique DDS keys eliminate duplicate/view-hidden rows; fail closed on missing required facts.
DO $$
BEGIN
 IF EXISTS (
 WITH runs AS MATERIALIZED (SELECT a.analysis_run_id,a.model_id,a.params,c.model_code,c.run_id
 FROM dmt.analysis_run a JOIN dds.clustering_model c USING(model_id)
 JOIN dmt.analysis_run anchor ON anchor.analysis_run_id=current_setting('budget_validation.nc_id')::bigint
 WHERE a.status='success' AND a.code_commit=anchor.code_commit AND a.method_version=anchor.method_version
 AND a.params->>'reference_model_id'=anchor.params->>'reference_model_id'),
 grain AS MATERIALIZED (
 SELECT DISTINCT r.run_id,o.region_id,o.year,o.budget_type_id,o.section_code
 FROM runs r JOIN dmt.metric_observation o USING(analysis_run_id))
 SELECT 1 FROM grain g
 WHERE NOT EXISTS (SELECT 1 FROM dds.scope_guard x WHERE (x.run_id,x.region_id,x.year)=(g.run_id,g.region_id,g.year))
 OR NOT EXISTS (SELECT 1 FROM dds.fact_budget_expense x WHERE
 (x.run_id,x.region_id,x.year,x.budget_type_id,x.section_code)=(g.run_id,g.region_id,g.year,g.budget_type_id,g.section_code))
 OR NOT EXISTS (SELECT 1 FROM dds.fact_budget_expense x WHERE
 (x.run_id,x.region_id,x.year,x.budget_type_id)=(g.run_id,g.region_id,g.year,g.budget_type_id) AND x.section_code='TOTAL')
 ) THEN RAISE EXCEPTION 'DMT visibility mismatch: required DDS grain missing'; END IF;
END $$;
DO $$ BEGIN
 RAISE NOTICE 'DONE visibility_guard: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START directional_agreement';
END $$;
WITH runs AS MATERIALIZED (SELECT a.analysis_run_id,a.model_id,a.params,c.model_code,c.run_id
 FROM dmt.analysis_run a JOIN dds.clustering_model c USING(model_id)
 WHERE a.status='success' AND a.analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 obs AS MATERIALIZED (
 SELECT r.model_code,o.analysis_run_id,o.observation_id,o.region_id,o.year,o.budget_type_id,o.section_code,o.metric_id,m.metric_code
 FROM runs r JOIN dmt.metric_observation o USING(analysis_run_id) JOIN dmt.dim_metric m USING(metric_id)),
 s AS NOT MATERIALIZED (
 SELECT o.*,v.signal_type,v.decision,v.relative_delta_pct,v.baseline_count
 FROM obs o JOIN dmt.signal_result v USING(observation_id)),
 states AS (
 SELECT signal_type,region_id,year,budget_type_id,section_code,metric_id,metric_code,model_code,
 CASE WHEN decision='signal' AND relative_delta_pct>0 THEN 'above'
 WHEN decision='signal' AND relative_delta_pct<0 THEN 'below' ELSE decision END direction FROM s),
 p AS (
 SELECT signal_type,region_id,year,budget_type_id,section_code,metric_id,metric_code,
 max(direction) FILTER(WHERE model_code='NC') nc,max(direction) FILTER(WHERE model_code='NCF') ncf
 FROM states GROUP BY 1,2,3,4,5,6,7
 HAVING count(*) FILTER(WHERE model_code='NC')=1 AND count(*) FILTER(WHERE model_code='NCF')=1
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
DO $$ BEGIN
 RAISE NOTICE 'DONE directional_agreement: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START signal_rates';
END $$;
WITH runs AS MATERIALIZED (SELECT a.analysis_run_id,a.model_id,a.params,c.model_code,c.run_id
 FROM dmt.analysis_run a JOIN dds.clustering_model c USING(model_id)
 WHERE a.status='success' AND a.analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 obs AS MATERIALIZED (
 SELECT r.model_code,o.analysis_run_id,o.observation_id,o.region_id,o.year,o.budget_type_id,o.section_code,o.metric_id,m.metric_code
 FROM runs r JOIN dmt.metric_observation o USING(analysis_run_id) JOIN dmt.dim_metric m USING(metric_id)),
 s AS NOT MATERIALIZED (
 SELECT o.*,v.signal_type,v.decision,v.relative_delta_pct,v.baseline_count
 FROM obs o JOIN dmt.signal_result v USING(observation_id))
SELECT model_code,signal_type,year,section_code,metric_code,
 count(*) FILTER(WHERE decision IN ('signal','no_signal')) evaluable,
 count(*) FILTER(WHERE decision='signal' AND relative_delta_pct>0) above,
 count(*) FILTER(WHERE decision='signal' AND relative_delta_pct<0) below,
 count(*) FILTER(WHERE decision='not_evaluable') not_evaluable,
 count(*) FILTER(WHERE decision='diagnostic') diagnostic,
 count(*) FILTER(WHERE decision='signal')::numeric/NULLIF(count(*) FILTER(WHERE decision IN ('signal','no_signal')),0) signal_rate
FROM s
GROUP BY 1,2,3,4,5 ORDER BY 1,2,3,4,5;
DO $$ BEGIN
 RAISE NOTICE 'DONE signal_rates: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START persistence';
END $$;
WITH runs AS MATERIALIZED (SELECT a.analysis_run_id,a.model_id,a.params,c.model_code,c.run_id
 FROM dmt.analysis_run a JOIN dds.clustering_model c USING(model_id)
 WHERE a.status='success' AND a.analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 obs AS MATERIALIZED (
 SELECT r.model_code,o.analysis_run_id,o.observation_id,o.region_id,o.year,o.budget_type_id,o.section_code,o.metric_id,m.metric_code
 FROM runs r JOIN dmt.metric_observation o USING(analysis_run_id) JOIN dmt.dim_metric m USING(metric_id)),
 s AS NOT MATERIALIZED (
 SELECT o.*,v.signal_type,v.decision,v.relative_delta_pct,v.baseline_count
 FROM obs o JOIN dmt.signal_result v USING(observation_id)),
 directions AS (
 SELECT analysis_run_id,model_code,region_id,budget_type_id,section_code,metric_id,metric_code,signal_type,year,
 CASE WHEN decision='signal' THEN sign(relative_delta_pct) WHEN decision='no_signal' THEN 0 END direction
 FROM s),
 lagged AS (
 SELECT *,lag(year) OVER w previous_year,lag(direction) OVER w previous_direction FROM directions
 WINDOW w AS (PARTITION BY analysis_run_id,region_id,budget_type_id,section_code,metric_id,signal_type ORDER BY year)),
 p AS (SELECT * FROM lagged WHERE previous_year=year-1)
SELECT model_code,signal_type,section_code,metric_code,
 count(*) FILTER(WHERE direction IS NOT NULL AND previous_direction IS NOT NULL) evaluable_adjacent_pairs,
 count(*) FILTER(WHERE direction=previous_direction AND direction<>0) same_direction_adjacent,
 count(*) FILTER(WHERE direction=-previous_direction AND direction<>0) opposite_adjacent
FROM p GROUP BY 1,2,3,4 ORDER BY 1,2,3,4;
DO $$ BEGIN
 RAISE NOTICE 'DONE persistence: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START peer_distances';
END $$;
WITH runs AS MATERIALIZED (SELECT a.analysis_run_id,a.model_id,a.params,c.model_code,c.run_id
 FROM dmt.analysis_run a JOIN dds.clustering_model c USING(model_id)
 WHERE a.status='success' AND a.analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 obs AS MATERIALIZED (
 SELECT r.model_code,o.analysis_run_id,o.observation_id,o.region_id,o.year,o.budget_type_id,o.section_code,o.metric_id,m.metric_code
 FROM runs r JOIN dmt.metric_observation o USING(analysis_run_id) JOIN dmt.dim_metric m USING(metric_id)),
 s AS NOT MATERIALIZED (
 SELECT o.*,v.signal_type,v.decision,v.relative_delta_pct,v.baseline_count
 FROM obs o JOIN dmt.signal_result v USING(observation_id)),
 p AS (
 SELECT s.model_code,s.observation_id,s.baseline_count,
 avg(r.reference_distance) mean_distance,max(r.reference_distance) max_distance
 FROM s JOIN dmt.signal_reference_member r USING(observation_id,signal_type)
 WHERE s.signal_type='structural'
 GROUP BY 1,2,3)
SELECT model_code,baseline_count,count(*) observations,percentile_cont(.5) WITHIN GROUP(ORDER BY mean_distance) median_mean_distance,max(max_distance) max_distance FROM p GROUP BY 1,2 ORDER BY 1,2;
DO $$ BEGIN
 RAISE NOTICE 'DONE peer_distances: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START cluster_profiles';
END $$;
WITH m AS MATERIALIZED (SELECT model_id FROM dmt.analysis_run WHERE analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 x AS (SELECT v.model_id,a.cluster_no,f.feature_no,f.transform_code,
 CASE WHEN f.transform_code='ln' THEN exp(v.transformed_value) ELSE v.transformed_value END raw_value
 FROM dds.model_feature_value v JOIN m USING(model_id) JOIN dds.model_feature f USING(model_id,feature_no)
 JOIN dds.region_cluster a USING(model_id,region_id) WHERE v.value_status='observed')
SELECT model_id,cluster_no,feature_no,transform_code,count(*) n,avg(raw_value) mean,
 percentile_cont(.25) WITHIN GROUP(ORDER BY raw_value) q25,
 percentile_cont(.5) WITHIN GROUP(ORDER BY raw_value) median,
 percentile_cont(.75) WITHIN GROUP(ORDER BY raw_value) q75
FROM x GROUP BY 1,2,3,4 ORDER BY 1,2,3;
DO $$ BEGIN
 RAISE NOTICE 'DONE cluster_profiles: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START silhouette';
END $$;
WITH m AS MATERIALIZED (SELECT model_id FROM dmt.analysis_run WHERE analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
 vals AS MATERIALIZED (
 SELECT v.model_id,v.region_id,v.feature_no,v.standardized_value FROM dds.model_feature_value v JOIN m USING(model_id)
 WHERE v.value_status='observed'),
 d AS (SELECT x.model_id,x.region_id,y.region_id peer,sqrt(sum(power(x.standardized_value-y.standardized_value,2))) distance
 FROM vals x JOIN vals y USING(model_id,feature_no)
 WHERE x.region_id<>y.region_id
 GROUP BY 1,2,3),
 c AS (SELECT d.model_id,d.region_id,x.cluster_no,y.cluster_no peer_cluster,avg(d.distance) avg_distance FROM d
 JOIN dds.region_cluster x ON (x.model_id,x.region_id)=(d.model_id,d.region_id)
 JOIN dds.region_cluster y ON (y.model_id,y.region_id)=(d.model_id,d.peer)
 GROUP BY 1,2,3,4),
 ab AS (SELECT model_id,region_id,cluster_no,max(avg_distance) FILTER(WHERE cluster_no=peer_cluster) a,min(avg_distance) FILTER(WHERE cluster_no<>peer_cluster) b FROM c GROUP BY 1,2,3)
SELECT model_id,region_id,cluster_no,CASE WHEN a IS NULL OR greatest(a,b)=0 THEN 0 ELSE (b-a)/greatest(a,b) END silhouette FROM ab ORDER BY 1,2;
DO $$ BEGIN
 RAISE NOTICE 'DONE silhouette: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
DO $$ BEGIN
 PERFORM set_config('budget_validation.stage_started',clock_timestamp()::text,true);
 RAISE NOTICE 'START sensitivity';
END $$;
WITH runs AS MATERIALIZED (SELECT a.analysis_run_id,a.model_id,a.params,c.model_code,c.run_id
 FROM dmt.analysis_run a JOIN dds.clustering_model c USING(model_id)
 JOIN dmt.analysis_run anchor ON anchor.analysis_run_id=current_setting('budget_validation.nc_id')::bigint
 WHERE a.status='success' AND a.code_commit=anchor.code_commit AND a.method_version=anchor.method_version
 AND a.params->>'reference_model_id'=anchor.params->>'reference_model_id'),
 obs AS MATERIALIZED (
 SELECT o.analysis_run_id,o.observation_id,m.metric_code FROM runs r JOIN dmt.metric_observation o USING(analysis_run_id)
 JOIN dmt.dim_metric m USING(metric_id)),
 counts AS (
 SELECT o.analysis_run_id,v.signal_type,o.metric_code,
 count(*) FILTER(WHERE v.decision='signal' AND v.relative_delta_pct>0) above,
 count(*) FILTER(WHERE v.decision='signal' AND v.relative_delta_pct<0) below,
 count(*) FILTER(WHERE v.decision IN ('signal','no_signal')) evaluable
 FROM obs o JOIN dmt.signal_result v USING(observation_id)
 GROUP BY 1,2,3)
SELECT r.analysis_run_id,r.model_code,r.params->>'k' k,r.params->>'radius_quantile' q,r.params->>'threshold_pct' threshold,
 c.signal_type,c.metric_code,c.above,c.below,c.evaluable
FROM counts c JOIN runs r USING(analysis_run_id)
ORDER BY 1,6,7;
DO $$ BEGIN
 RAISE NOTICE 'DONE sensitivity: % seconds',round(extract(epoch FROM clock_timestamp()-current_setting('budget_validation.stage_started')::timestamptz),3);
END $$;
COMMIT;
