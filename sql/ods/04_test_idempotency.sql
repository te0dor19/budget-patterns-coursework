BEGIN;
SELECT pg_advisory_xact_lock(182026,1);
CREATE TEMP TABLE ods_before ON COMMIT DROP AS SELECT 'region' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.region t UNION ALL
SELECT 'region_source_map' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.region_source_map t UNION ALL
SELECT 'processed_batch' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.processed_batch t UNION ALL
SELECT 'budget_expense_hist' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.budget_expense_hist t UNION ALL
SELECT 'regional_indicator_hist' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.regional_indicator_hist t UNION ALL
SELECT 'treasury_lineage' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.treasury_lineage t UNION ALL
SELECT 'rosstat_lineage' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.rosstat_lineage t;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM stage.load_batch b WHERE b.status='success' AND NOT EXISTS (SELECT 1 FROM ods.processed_batch p WHERE p.batch_id=b.batch_id)) THEN RAISE EXCEPTION 'First apply pending batches'; END IF;
 IF EXISTS (SELECT 1 FROM ods.apply_pending()) THEN RAISE EXCEPTION 'Unexpected reprocessing'; END IF;
END $$;
CREATE TEMP TABLE ods_after ON COMMIT DROP AS SELECT 'region' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.region t UNION ALL
SELECT 'region_source_map' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.region_source_map t UNION ALL
SELECT 'processed_batch' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.processed_batch t UNION ALL
SELECT 'budget_expense_hist' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.budget_expense_hist t UNION ALL
SELECT 'regional_indicator_hist' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.regional_indicator_hist t UNION ALL
SELECT 'treasury_lineage' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.treasury_lineage t UNION ALL
SELECT 'rosstat_lineage' AS object_name,count(*) AS n,md5(coalesce(string_agg(to_jsonb(t)::text,E'\n' ORDER BY to_jsonb(t)::text),'')) AS fingerprint FROM ods.rosstat_lineage t;
DO $$ BEGIN
 IF EXISTS (SELECT * FROM ods_before EXCEPT SELECT * FROM ods_after) OR EXISTS (SELECT * FROM ods_after EXCEPT SELECT * FROM ods_before)
 THEN RAISE EXCEPTION 'ODS idempotency failed'; END IF;
END $$;
SELECT object_name,n,'PASS' AS idempotency FROM ods_after ORDER BY object_name;
COMMIT;
