-- pgAdmin: first executable statement must be BEGIN; run ROLLBACK separately if needed.
-- IDs 1=NC and 2=NCF are confirmed for the user's local database (DDS run 1).
-- Other installations: edit IDs only after inspecting dds.clustering_model.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = notice;
SET LOCAL statement_timeout = '10min';
CREATE TEMP TABLE chosen_models(model_id bigint,reference_id bigint,model_code text) ON COMMIT DROP;
INSERT INTO chosen_models VALUES (1,1,'NC'),(2,1,'NCF');
CREATE TEMP TABLE accepted_runs(model_id bigint,model_code text,analysis_run_id bigint,calc_seconds numeric,dq_seconds numeric) ON COMMIT DROP;
CREATE TEMP TABLE accepted_dq(analysis_run_id bigint,check_name text,result text) ON COMMIT DROP;
DO $$
DECLARE m record; a bigint; t timestamptz; c numeric; d numeric; n integer;
BEGIN
 IF (SELECT count(*) FROM chosen_models ch JOIN dds.clustering_model cm USING(model_id)
 WHERE cm.model_code=ch.model_code AND cm.model_status='fitted' AND cm.feature_spec_version='approved-two-level-v1')<>2
 THEN RAISE EXCEPTION 'Unexpected primary model IDs; inspect DDS before proceeding'; END IF;
 FOR m IN SELECT * FROM chosen_models ORDER BY model_id LOOP
   t:=clock_timestamp();
   a:=dmt.apply_analysis(m.model_id,m.reference_id);
   c:=extract(epoch FROM clock_timestamp()-t);
   RAISE NOTICE 'Primary % run % calc_seconds=%; starting DQ',m.model_code,a,c;
   t:=clock_timestamp();
   INSERT INTO accepted_dq SELECT a,q.check_name,q.result FROM dmt.quality(a) q;
   GET DIAGNOSTICS n=ROW_COUNT;
   d:=extract(epoch FROM clock_timestamp()-t);
   IF n<>26 OR EXISTS(SELECT 1 FROM accepted_dq WHERE analysis_run_id=a AND result IS DISTINCT FROM 'PASS') THEN
      RAISE EXCEPTION 'DMT DQ failed: model %, run %, checks %',m.model_code,a,n;
   END IF;
   INSERT INTO accepted_runs VALUES (m.model_id,m.model_code,a,c,d);
   RAISE NOTICE 'Primary % run % 26 PASS; dq_seconds=%',m.model_code,a,d;
 END LOOP;
END $$;
SELECT r.*,count(*) FILTER(WHERE q.result='PASS') AS dq_pass FROM accepted_runs r JOIN accepted_dq q USING(analysis_run_id) GROUP BY 1,2,3,4,5 ORDER BY 1;
COMMIT;
