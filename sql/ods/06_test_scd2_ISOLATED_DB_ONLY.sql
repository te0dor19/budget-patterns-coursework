-- OPTIONAL integration test. NEVER execute on budget_patterns.
-- Restore a copy of the database as budget_patterns_ods_test first.
-- All fixture writes target the copy only; the transaction ends with rollback.
BEGIN;
DO $$
DECLARE old_t bigint; old_r bigint; new_t bigint; new_r bigint; result record;
BEGIN
 IF current_database()<>'budget_patterns_ods_test' THEN
   RAISE EXCEPTION 'Use isolated budget_patterns_ods_test only';
 END IF;
 PERFORM pg_advisory_xact_lock(182026,1);
 SELECT max(batch_id) INTO old_t FROM ods.processed_batch WHERE source_system='treasury';
 SELECT max(batch_id) INTO old_r FROM ods.processed_batch WHERE source_system='rosstat';
 IF old_t IS NULL OR old_r IS NULL OR EXISTS (SELECT 1 FROM stage.load_batch b WHERE status='success' AND NOT EXISTS (SELECT 1 FROM ods.processed_batch p WHERE p.batch_id=b.batch_id)) THEN RAISE EXCEPTION 'Apply all real snapshots first'; END IF;
 INSERT INTO stage.load_batch(source_system,source_file,file_sha256,finished_at,rows_loaded,status)
 VALUES('treasury','ODS_TEST_ONLY',repeat('a',64),clock_timestamp(),5100,'success') RETURNING batch_id INTO new_t;
 INSERT INTO stage.treasury_raw
 SELECT (jsonb_populate_record(NULL::stage.treasury_raw,to_jsonb(r)||jsonb_build_object('batch_id',new_t)
  || CASE WHEN treasury_code=(SELECT source_key FROM ods.region_source_map WHERE source_system='treasury' AND region_id='R001') AND year=2024 AND section_code IN ('0100','TOTAL')
  THEN jsonb_build_object('executed_rub',executed_rub+1) ELSE '{}'::jsonb END)).*
 FROM stage.treasury_raw r WHERE batch_id=old_t;
 INSERT INTO stage.load_batch(source_system,source_file,file_sha256,finished_at,rows_loaded,status)
 VALUES('rosstat','ODS_TEST_ONLY',repeat('b',64),clock_timestamp(),340,'success') RETURNING batch_id INTO new_r;
 INSERT INTO stage.rosstat_raw
 SELECT (jsonb_populate_record(NULL::stage.rosstat_raw,to_jsonb(r)||jsonb_build_object('batch_id',new_r)
  || CASE WHEN region=(SELECT source_key FROM ods.region_source_map WHERE source_system='rosstat' AND region_id='R001') AND year=2024
  THEN jsonb_build_object('age_0_17_pct',17.25) ELSE '{}'::jsonb END)).*
 FROM stage.rosstat_raw r WHERE batch_id=old_r;
 FOR result IN SELECT * FROM ods.apply_pending() LOOP
  IF result.applied_batch_id=new_t AND (result.new_keys<>0 OR result.revised_keys<>2 OR result.same_keys<>5098) THEN RAISE EXCEPTION 'Treasury revision counts incorrect'; END IF;
  IF result.applied_batch_id=new_r AND (result.new_keys<>0 OR result.revised_keys<>1 OR result.same_keys<>339) THEN RAISE EXCEPTION 'Rosstat revision counts incorrect'; END IF;
 END LOOP;
 IF (SELECT count(*) FROM ods.processed_batch WHERE batch_id IN (new_t,new_r))<>2
 OR (SELECT count(*) FROM ods.budget_expense_hist WHERE origin_batch_id=new_t AND is_current)<>2
 OR (SELECT count(*) FROM ods.regional_indicator_hist WHERE origin_batch_id=new_r AND is_current)<>1
 OR (SELECT count(*) FROM ods.budget_expense_hist h JOIN ods.processed_batch p ON p.batch_id=new_t AND h.valid_to=p.processed_at WHERE h.region_id='R001' AND h.year=2024 AND h.section_code IN ('0100','TOTAL'))<>2
 OR (SELECT count(*) FROM ods.regional_indicator_hist h JOIN ods.processed_batch p ON p.batch_id=new_r AND h.valid_to=p.processed_at WHERE h.region_id='R001' AND h.year=2024 AND h.age_0_17_pct IS NULL)<>1
 OR EXISTS (SELECT 1 FROM ods.apply_pending())
 THEN RAISE EXCEPTION 'SCD2 acceptance failed'; END IF;
 RAISE NOTICE 'PASS: changed snapshots, NULL to value, version boundaries and repeat';
END $$;
ROLLBACK;
