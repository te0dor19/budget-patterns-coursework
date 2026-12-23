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
COMMIT;
