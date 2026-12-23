-- All successful DMT runs must already exist. Replays same parameters; no new rows.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT pg_advisory_xact_lock(182026,4);
CREATE TEMP TABLE dmt_before(table_name text PRIMARY KEY,n bigint,h text) ON COMMIT DROP;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['dim_metric','analysis_run','metric_observation','signal_result','signal_reference_member'] LOOP
 EXECUTE format('INSERT INTO dmt_before SELECT %L,count(*),encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E''\n'' ORDER BY to_jsonb(x)::text COLLATE "C"),''''),''UTF8'')),''hex'') FROM dmt.%I x',t,t);
 END LOOP;
END $$;
DO $$ DECLARE a record; b bigint; v_code text; BEGIN
 v_code:=encode(sha256(convert_to(pg_get_functiondef('dmt.apply_analysis(bigint,bigint,integer,numeric,numeric,text)'::regprocedure)||'dmt-v1-20261221','UTF8')),'hex');
 IF NOT EXISTS(SELECT 1 FROM dmt.analysis_run WHERE status='success' AND code_commit=v_code AND method_version='two-level-v1') THEN RAISE EXCEPTION 'No successful runs for current implementation/default code tag to replay'; END IF;
 FOR a IN SELECT * FROM dmt.analysis_run WHERE status='success' AND method_version='two-level-v1' AND code_commit=v_code LOOP
 b:=dmt.apply_analysis(a.model_id,(a.params->>'reference_model_id')::bigint,(a.params->>'k')::integer,(a.params->>'radius_quantile')::numeric,(a.params->>'threshold_pct')::numeric);
 IF b<>a.analysis_run_id THEN RAISE EXCEPTION 'Run changed: % -> %',a.analysis_run_id,b; END IF;
 END LOOP;
END $$;
DO $$ DECLARE a record; n bigint; h text; BEGIN
 FOR a IN SELECT * FROM dmt_before LOOP
 EXECUTE format('SELECT count(*),encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E''\n'' ORDER BY to_jsonb(x)::text COLLATE "C"),''''),''UTF8'')),''hex'') FROM dmt.%I x',a.table_name) INTO n,h;
 IF (a.n,a.h) IS DISTINCT FROM (n,h) THEN RAISE EXCEPTION 'Fingerprint changed: %',a.table_name; END IF;
 RAISE NOTICE 'PASS %: % rows unchanged',a.table_name,n;
 END LOOP;
END $$;
COMMIT;
