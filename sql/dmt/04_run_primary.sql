-- pgAdmin: first inspect approved IDs; then EDIT NC and NCF IDs below.
SELECT model_id,run_id,model_code,environment_sha256,code_commit FROM dds.clustering_model
 WHERE model_status='fitted' AND feature_spec_version='approved-two-level-v1' ORDER BY model_id;
-- Replace 0 with your NC model_id, then NCF model_id. No automatic latest.
BEGIN ISOLATION LEVEL REPEATABLE READ;
CREATE TEMP TABLE chosen_models(model_id bigint,reference_id bigint) ON COMMIT DROP;
INSERT INTO chosen_models VALUES (0,0),(0,0); -- EDIT: (NC,NC),(NCF,NC)
CREATE TEMP TABLE accepted_runs ON COMMIT DROP AS
 SELECT dmt.apply_analysis(model_id,reference_id) AS analysis_run_id FROM chosen_models;
SELECT a.analysis_run_id,q.* FROM accepted_runs a CROSS JOIN LATERAL dmt.quality(a.analysis_run_id) q;
DO $$ BEGIN IF EXISTS(SELECT 1 FROM accepted_runs a CROSS JOIN LATERAL dmt.quality(a.analysis_run_id) q WHERE q.result<>'PASS') THEN RAISE EXCEPTION 'DMT DQ failed'; END IF; END $$;
SELECT * FROM accepted_runs;
COMMIT;
