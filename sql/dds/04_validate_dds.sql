-- Read-only. Must show 22 PASS for the selected snapshot.
SELECT v.check_name,CASE WHEN v.passed THEN 'PASS' ELSE 'FAIL' END AS result
FROM dds.latest_success_run r CROSS JOIN LATERAL dds.validate_run(r.run_id) v ORDER BY check_name;
SELECT r.run_id,r.treasury_batch_id,r.rosstat_batch_id,r.status,
 (SELECT count(*) FROM dds.fact_budget_expense b WHERE b.run_id=r.run_id) AS budget_rows,
 (SELECT count(*) FROM dds.fact_regional_indicator i WHERE i.run_id=r.run_id) AS indicator_rows,
 (SELECT count(*) FROM dds.region_period_scope s WHERE s.run_id=r.run_id) AS scope_rows,
 (SELECT count(*) FROM dds.fact_budget_expense b WHERE b.run_id=r.run_id AND executed_rub IS NULL) AS execution_null,
 (SELECT count(*) FROM dds.fact_budget_expense b WHERE b.run_id=r.run_id AND approved_rub IS NULL) AS plan_null,
 (SELECT count(*) FROM dds.fact_regional_indicator i WHERE i.run_id=r.run_id AND value IS NULL) AS indicator_null
FROM dds.latest_success_run r;
SELECT d.indicator_code,count(*) AS rows,count(*) FILTER(WHERE f.value IS NULL) AS nulls
FROM dds.fact_regional_indicator f JOIN dds.latest_success_run r USING(run_id) JOIN dds.dim_indicator d USING(indicator_id) GROUP BY d.indicator_code ORDER BY d.indicator_code;
SELECT region_id,year,cross_source_status,structural_status,temporal_prev_status,allow_cross_source,allow_structural,allow_temporal
FROM dds.scope_guard JOIN dds.latest_success_run USING(run_id) WHERE region_id='R033' ORDER BY year;
