-- Run after load in pgAdmin Query Tool, connected to budget_patterns.
SELECT current_database(), version();
SELECT batch_id, source_system, source_file, status, rows_loaded, started_at, finished_at, error_message
FROM stage.load_batch ORDER BY batch_id;

SELECT q.* FROM stage.treasury_quality q
JOIN stage.load_batch b USING (batch_id) WHERE b.status='success' ORDER BY batch_id;
SELECT q.* FROM stage.rosstat_quality q
JOIN stage.load_batch b USING (batch_id) WHERE b.status='success' ORDER BY batch_id;

-- Inspect latest successful snapshot only, not a sum across historical batches.
WITH latest AS (
    SELECT max(batch_id) AS batch_id FROM stage.load_batch
    WHERE status='success' AND source_system='treasury'
)
SELECT year, count(*) AS rows, count(DISTINCT treasury_code) AS regions,
       count(*) FILTER (WHERE section_code='TOTAL') AS totals,
       count(*) FILTER (WHERE executed_rub IS NULL) AS execution_nulls,
       count(*) FILTER (WHERE approved_rub IS NULL) AS plan_nulls
FROM stage.treasury_raw JOIN latest USING (batch_id)
GROUP BY year ORDER BY year;

WITH latest AS (
    SELECT max(batch_id) AS batch_id FROM stage.load_batch
    WHERE status='success' AND source_system='rosstat'
)
SELECT year, count(*) AS rows, count(*) FILTER (WHERE population_annual_mean_thousand IS NULL) AS population_nulls,
       count(*) FILTER (WHERE density_land_2021_person_km2 IS NULL) AS density_nulls
FROM stage.rosstat_raw JOIN latest USING (batch_id)
GROUP BY year ORDER BY year;
