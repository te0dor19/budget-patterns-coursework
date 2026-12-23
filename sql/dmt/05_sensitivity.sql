-- Only after primary DQ, repeat and PR10 comparison PASS. Confirm IDs in your database.
-- 20 scenarios, including the 2 primary runs, in one transaction.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages=notice;
SET LOCAL statement_timeout='30min';
CREATE TEMP TABLE sens_models(code text,model_id bigint) ON COMMIT DROP;
INSERT INTO sens_models VALUES ('NC',1),('NCF',2),('NC_K6',3),('NCF_PAM',4),('NC_WARD',5),('NCF_WARD',6);
CREATE TEMP TABLE sens_runs(code text,k integer,q numeric,t numeric,analysis_run_id bigint,calc_seconds numeric,dq_seconds numeric) ON COMMIT DROP;
CREATE TEMP TABLE sens_dq(analysis_run_id bigint,check_name text,result text) ON COMMIT DROP;
DO $$
DECLARE m record; a bigint; ts timestamptz; c numeric; d numeric; n integer; nc bigint;
BEGIN
 IF (SELECT count(*) FROM sens_models sm JOIN dds.clustering_model cm USING(model_id) WHERE sm.code=cm.model_code AND cm.model_status='fitted' AND cm.feature_spec_version='approved-two-level-v1')<>6 THEN RAISE EXCEPTION 'Incorrect model IDs'; END IF;
 SELECT model_id INTO STRICT nc FROM sens_models WHERE code='NC';
 FOR m IN SELECT sm.*,s.k,s.q,s.t FROM sens_models sm CROSS JOIN (VALUES(5,.9,15),(7,.9,15),(10,.9,15),(5,.8,15),(5,.95,15),(5,.9,5),(5,.9,10),(5,.9,20)) s(k,q,t)
 WHERE sm.code IN ('NC','NCF') OR (s.k,s.q,s.t)=(5,.9,15) ORDER BY sm.model_id,s.k,s.q,s.t LOOP
  ts:=clock_timestamp(); a:=dmt.apply_analysis(m.model_id,nc,m.k,m.q,m.t); c:=extract(epoch FROM clock_timestamp()-ts);
  ts:=clock_timestamp(); INSERT INTO sens_dq SELECT a,q.check_name,q.result FROM dmt.quality(a) q; GET DIAGNOSTICS n=ROW_COUNT; d:=extract(epoch FROM clock_timestamp()-ts);
  IF n<>26 OR EXISTS(SELECT 1 FROM sens_dq WHERE analysis_run_id=a AND result IS DISTINCT FROM 'PASS') THEN RAISE EXCEPTION 'Sensitivity DQ failed: % %',a,n; END IF;
  INSERT INTO sens_runs VALUES(m.code,m.k,m.q,m.t,a,c,d);
  RAISE NOTICE 'Sensitivity model=% k=% q=% t=% run=% calc_seconds=% dq_seconds=% 26 PASS',m.code,m.k,m.q,m.t,a,c,d;
 END LOOP;
END $$;
SELECT sr.*,s.signal_type,s.metric_code,s.decision,count(*) FROM sens_runs sr JOIN dmt.v_all_signals s USING(analysis_run_id) GROUP BY sr.code,sr.k,sr.q,sr.t,sr.analysis_run_id,sr.calc_seconds,sr.dq_seconds,s.signal_type,s.metric_code,s.decision ORDER BY 1,2,3,4,8,9,10;
COMMIT;
