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
COMMIT;
