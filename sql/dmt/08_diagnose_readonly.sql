-- Run each SELECT separately in a fresh Query Tool. Does not modify any layer.
SELECT pid,state,clock_timestamp()-query_start AS elapsed,wait_event_type,wait_event,left(query,180) query_text FROM pg_stat_activity
WHERE datname=current_database() AND pid<>pg_backend_pid() AND state<>'idle' ORDER BY query_start;
SELECT schemaname,tablename,indexname,indexdef FROM pg_indexes WHERE schemaname='dmt' ORDER BY tablename,indexname;
SELECT schemaname,relname,n_live_tup,n_dead_tup,last_analyze,last_autoanalyze FROM pg_stat_user_tables WHERE schemaname IN ('dds','dmt') ORDER BY 1,2;
SELECT analysis_run_id,model_id,status,finished_at-started_at AS calculation_time,code_commit FROM dmt.analysis_run ORDER BY analysis_run_id;
-- Edit ID to an existing successful result. EXPLAIN (without ANALYZE) does NOT run DQ.
EXPLAIN (VERBOSE, COSTS, SETTINGS) SELECT * FROM dmt.quality(1);
-- Function-local settings prevent inlining: EXPLAIN above shows Function Scan.
-- To measure actual execution on an already committed successful run, execute separately:
-- EXPLAIN (ANALYZE, BUFFERS, SETTINGS, SUMMARY) SELECT * FROM dmt.quality(1);
-- Never run EXPLAIN ANALYZE on apply_analysis unless explicitly intending writes.
-- Inspect the new reference lookup directly (edit 1 to a successful run ID).
-- EXPLAIN only, no execution; optionally add ANALYZE, BUFFERS after acceptance.
EXPLAIN (VERBOSE,COSTS,SETTINGS)
WITH o AS MATERIALIZED (
 SELECT observation_id,region_id,year,section_code,metric_id,metric_value
 FROM dmt.metric_observation WHERE analysis_run_id=1
)
SELECT r.observation_id,r.reference_observation_id,b.region_id,b.metric_value
FROM o JOIN dmt.signal_reference_member r USING(observation_id)
JOIN dmt.metric_observation b ON b.observation_id=r.reference_observation_id;
