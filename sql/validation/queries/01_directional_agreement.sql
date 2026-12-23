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
 WHERE a.status='success' AND a.analysis_run_id IN (current_setting('budget_validation.nc_id')::bigint,current_setting('budget_validation.ncf_id')::bigint)),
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
COMMIT;
