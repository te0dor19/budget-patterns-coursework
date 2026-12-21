-- Edit all 7 zeros below to match the six model IDs and the primary NC reference.
-- Each scenario has an immutable independent analysis_run. Primary runs reused.
BEGIN ISOLATION LEVEL REPEATABLE READ;
CREATE TEMP TABLE sens_models(code text,model_id bigint) ON COMMIT DROP;
INSERT INTO sens_models VALUES ('NC',0),('NCF',0),('NC_K6',0),('NCF_PAM',0),('NC_WARD',0),('NCF_WARD',0);
CREATE TEMP TABLE sens_runs ON COMMIT DROP AS
SELECT m.code,s.k,s.q,s.t,dmt.apply_analysis(m.model_id,0,s.k,s.q,s.t) AS analysis_run_id -- EDIT reference NC ID
FROM sens_models m CROSS JOIN (VALUES(5,.9,15),(7,.9,15),(10,.9,15),(5,.8,15),(5,.95,15),(5,.9,5),(5,.9,10),(5,.9,20)) s(k,q,t)
WHERE m.code IN ('NC','NCF') OR (s.k,s.q,s.t)=(5,.9,15);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM sens_runs a CROSS JOIN LATERAL dmt.quality(a.analysis_run_id) q WHERE q.result<>'PASS') THEN RAISE EXCEPTION 'DMT sensitivity DQ failed'; END IF; END $$;
SELECT sr.*,s.signal_type,s.metric_code,s.decision,count(*) FROM sens_runs sr JOIN dmt.v_all_signals s USING(analysis_run_id) GROUP BY sr.code,sr.k,sr.q,sr.t,sr.analysis_run_id,s.signal_type,s.metric_code,s.decision ORDER BY 1,2,3,4,6,7,8;
COMMIT;
