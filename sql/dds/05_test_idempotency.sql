BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT pg_advisory_xact_lock(182026,1);
SELECT pg_advisory_xact_lock(182026,2);
CREATE TEMP TABLE dds_before ON COMMIT DROP AS SELECT 'dim_federal_district' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_federal_district x UNION ALL
SELECT 'dim_region' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_region x UNION ALL
SELECT 'dim_period' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_period x UNION ALL
SELECT 'dim_budget_type' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_budget_type x UNION ALL
SELECT 'dim_budget_section' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_budget_section x UNION ALL
SELECT 'dim_unit' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_unit x UNION ALL
SELECT 'dim_indicator' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_indicator x UNION ALL
SELECT 'load_run' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.load_run x UNION ALL
SELECT 'fact_budget_expense' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.fact_budget_expense x UNION ALL
SELECT 'fact_regional_indicator' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.fact_regional_indicator x UNION ALL
SELECT 'region_period_scope' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.region_period_scope x UNION ALL
SELECT 'clustering_model' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.clustering_model x UNION ALL
SELECT 'model_feature' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.model_feature x UNION ALL
SELECT 'cluster' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.cluster x UNION ALL
SELECT 'region_cluster' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.region_cluster x UNION ALL
SELECT 'model_feature_value' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.model_feature_value x UNION ALL
SELECT 'cluster_centroid' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.cluster_centroid x;
CREATE TEMP TABLE dds_repeat ON COMMIT DROP AS
SELECT a.* FROM dds.latest_success_run r CROSS JOIN LATERAL dds.apply_snapshot(r.treasury_batch_id,r.rosstat_batch_id) a;
DO $$ BEGIN
 IF (SELECT count(*) FROM dds_repeat)<>1 OR NOT EXISTS(SELECT 1 FROM dds_repeat x JOIN dds.latest_success_run r ON x.snapshot_id=r.run_id WHERE x.result='SKIPPED') THEN RAISE EXCEPTION 'Repeat did not skip'; END IF;
END $$;
CREATE TEMP TABLE dds_after ON COMMIT DROP AS SELECT 'dim_federal_district' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_federal_district x UNION ALL
SELECT 'dim_region' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_region x UNION ALL
SELECT 'dim_period' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_period x UNION ALL
SELECT 'dim_budget_type' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_budget_type x UNION ALL
SELECT 'dim_budget_section' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_budget_section x UNION ALL
SELECT 'dim_unit' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_unit x UNION ALL
SELECT 'dim_indicator' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.dim_indicator x UNION ALL
SELECT 'load_run' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.load_run x UNION ALL
SELECT 'fact_budget_expense' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.fact_budget_expense x UNION ALL
SELECT 'fact_regional_indicator' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.fact_regional_indicator x UNION ALL
SELECT 'region_period_scope' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.region_period_scope x UNION ALL
SELECT 'clustering_model' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.clustering_model x UNION ALL
SELECT 'model_feature' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.model_feature x UNION ALL
SELECT 'cluster' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.cluster x UNION ALL
SELECT 'region_cluster' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.region_cluster x UNION ALL
SELECT 'model_feature_value' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.model_feature_value x UNION ALL
SELECT 'cluster_centroid' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.cluster_centroid x;
DO $$ BEGIN
 IF EXISTS(SELECT * FROM dds_before EXCEPT SELECT * FROM dds_after) OR EXISTS(SELECT * FROM dds_after EXCEPT SELECT * FROM dds_before) THEN RAISE EXCEPTION 'DDS idempotency failed'; END IF;
END $$;
SELECT object_name,n,'PASS' AS idempotency FROM dds_after ORDER BY object_name;
COMMIT;
