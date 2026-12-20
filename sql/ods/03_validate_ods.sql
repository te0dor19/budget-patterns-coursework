-- Read-only quality checks. Every row must be PASS.
WITH checks(name,passed) AS (
SELECT 'regions_85', ((SELECT count(*) FROM ods.region)=85)
UNION ALL
SELECT 'maps_170', ((SELECT count(*) FROM ods.region_source_map)=170)
UNION ALL
SELECT 'no_pending_success', (NOT EXISTS (SELECT 1 FROM stage.load_batch b WHERE status='success' AND NOT EXISTS (SELECT 1 FROM ods.processed_batch p WHERE p.batch_id=b.batch_id)))
UNION ALL
SELECT 'processed_metadata', (NOT EXISTS (SELECT 1 FROM ods.processed_batch p JOIN stage.load_batch b USING(batch_id) WHERE p.source_system<>b.source_system OR b.status<>'success' OR p.input_rows IS DISTINCT FROM b.rows_loaded))
UNION ALL
SELECT 'treasury_current_count', ((SELECT count(*) FROM ods.treasury_current)=5100)
UNION ALL
SELECT 'treasury_region_years', ((SELECT count(DISTINCT (region_id,year)) FROM ods.treasury_current)=340)
UNION ALL
SELECT 'treasury_lineage_all', (NOT EXISTS (SELECT 1 FROM ods.processed_batch p WHERE p.source_system='treasury' AND ((SELECT count(*) FROM ods.treasury_lineage l WHERE l.batch_id=p.batch_id)<>p.input_rows OR (SELECT count(*) FROM ods.treasury_input i WHERE i.batch_id=p.batch_id)<>p.input_rows)))
UNION ALL
SELECT 'treasury_lineage_payload_and_interval', (NOT EXISTS (SELECT 1 FROM ods.treasury_lineage l JOIN ods.budget_expense_hist h USING(version_id) JOIN ods.processed_batch p USING(batch_id) LEFT JOIN ods.treasury_input i USING(batch_id,csv_row_number) WHERE i.region_id IS NULL OR NOT (ROW(h.region_id,h.year,h.section_code,h.section_label,h.executed_rub,h.approved_rub,h.execution_status,h.plan_status,h.source_report_date) IS NOT DISTINCT FROM ROW(i.region_id,i.year,i.section_code,i.section_label,i.executed_rub,i.approved_rub,i.execution_status,i.plan_status,i.source_report_date)) OR p.processed_at<h.valid_from OR (h.valid_to IS NOT NULL AND p.processed_at>=h.valid_to)))
UNION ALL
SELECT 'treasury_origin', (NOT EXISTS (SELECT 1 FROM ods.budget_expense_hist h LEFT JOIN ods.treasury_lineage l ON l.batch_id=h.origin_batch_id AND l.csv_row_number=h.origin_csv_row_number AND l.version_id=h.version_id LEFT JOIN ods.processed_batch p ON p.batch_id=h.origin_batch_id WHERE l.version_id IS NULL OR p.processed_at IS DISTINCT FROM h.valid_from))
UNION ALL
SELECT 'treasury_intervals', (NOT EXISTS (SELECT 1 FROM (SELECT valid_from,valid_to,row_number() OVER w AS rn,lag(valid_to) OVER w AS prev_end,lead(valid_from) OVER w AS next_start FROM ods.budget_expense_hist WINDOW w AS (PARTITION BY region_id,year,section_code ORDER BY valid_from)) x WHERE (rn>1 AND prev_end IS DISTINCT FROM valid_from) OR valid_to IS DISTINCT FROM next_start))
UNION ALL
SELECT 'treasury_latest_match', (NOT EXISTS (SELECT 1 FROM ods.treasury_input i LEFT JOIN ods.treasury_current h ON h.region_id=i.region_id AND h.year=i.year AND h.section_code=i.section_code WHERE i.batch_id=(SELECT max(batch_id) FROM ods.processed_batch WHERE source_system='treasury') AND (h.version_id IS NULL OR NOT (ROW(h.region_id,h.year,h.section_code,h.section_label,h.executed_rub,h.approved_rub,h.execution_status,h.plan_status,h.source_report_date) IS NOT DISTINCT FROM ROW(i.region_id,i.year,i.section_code,i.section_label,i.executed_rub,i.approved_rub,i.execution_status,i.plan_status,i.source_report_date)))))
UNION ALL
SELECT 'rosstat_current_count', ((SELECT count(*) FROM ods.rosstat_current)=340)
UNION ALL
SELECT 'rosstat_region_years', ((SELECT count(DISTINCT (region_id,year)) FROM ods.rosstat_current)=340)
UNION ALL
SELECT 'rosstat_lineage_all', (NOT EXISTS (SELECT 1 FROM ods.processed_batch p WHERE p.source_system='rosstat' AND ((SELECT count(*) FROM ods.rosstat_lineage l WHERE l.batch_id=p.batch_id)<>p.input_rows OR (SELECT count(*) FROM ods.rosstat_input i WHERE i.batch_id=p.batch_id)<>p.input_rows)))
UNION ALL
SELECT 'rosstat_lineage_payload_and_interval', (NOT EXISTS (SELECT 1 FROM ods.rosstat_lineage l JOIN ods.regional_indicator_hist h USING(version_id) JOIN ods.processed_batch p USING(batch_id) LEFT JOIN ods.rosstat_input i USING(batch_id,csv_row_number) WHERE i.region_id IS NULL OR NOT (ROW(h.region_id,h.year,h.population_year_end_thousand,h.population_annual_mean_thousand,h.urban_share_pct,h.below_working_age_pct,h.above_working_age_pct,h.cpi_dec_dec_pct,h.fixed_basket_rub,h.fixed_basket_relative_rf_pct,h.grp_per_capita_rub,h.land_area_km2_2021,h.density_land_2021_person_km2,h.age_0_17_pct,h.age_65_plus_pct,h.cpi_annual_average_pct) IS NOT DISTINCT FROM ROW(i.region_id,i.year,i.population_year_end_thousand,i.population_annual_mean_thousand,i.urban_share_pct,i.below_working_age_pct,i.above_working_age_pct,i.cpi_dec_dec_pct,i.fixed_basket_rub,i.fixed_basket_relative_rf_pct,i.grp_per_capita_rub,i.land_area_km2_2021,i.density_land_2021_person_km2,i.age_0_17_pct,i.age_65_plus_pct,i.cpi_annual_average_pct)) OR p.processed_at<h.valid_from OR (h.valid_to IS NOT NULL AND p.processed_at>=h.valid_to)))
UNION ALL
SELECT 'rosstat_origin', (NOT EXISTS (SELECT 1 FROM ods.regional_indicator_hist h LEFT JOIN ods.rosstat_lineage l ON l.batch_id=h.origin_batch_id AND l.csv_row_number=h.origin_csv_row_number AND l.version_id=h.version_id LEFT JOIN ods.processed_batch p ON p.batch_id=h.origin_batch_id WHERE l.version_id IS NULL OR p.processed_at IS DISTINCT FROM h.valid_from))
UNION ALL
SELECT 'rosstat_intervals', (NOT EXISTS (SELECT 1 FROM (SELECT valid_from,valid_to,row_number() OVER w AS rn,lag(valid_to) OVER w AS prev_end,lead(valid_from) OVER w AS next_start FROM ods.regional_indicator_hist WINDOW w AS (PARTITION BY region_id,year ORDER BY valid_from)) x WHERE (rn>1 AND prev_end IS DISTINCT FROM valid_from) OR valid_to IS DISTINCT FROM next_start))
UNION ALL
SELECT 'rosstat_latest_match', (NOT EXISTS (SELECT 1 FROM ods.rosstat_input i LEFT JOIN ods.rosstat_current h ON h.region_id=i.region_id AND h.year=i.year WHERE i.batch_id=(SELECT max(batch_id) FROM ods.processed_batch WHERE source_system='rosstat') AND (h.version_id IS NULL OR NOT (ROW(h.region_id,h.year,h.population_year_end_thousand,h.population_annual_mean_thousand,h.urban_share_pct,h.below_working_age_pct,h.above_working_age_pct,h.cpi_dec_dec_pct,h.fixed_basket_rub,h.fixed_basket_relative_rf_pct,h.grp_per_capita_rub,h.land_area_km2_2021,h.density_land_2021_person_km2,h.age_0_17_pct,h.age_65_plus_pct,h.cpi_annual_average_pct) IS NOT DISTINCT FROM ROW(i.region_id,i.year,i.population_year_end_thousand,i.population_annual_mean_thousand,i.urban_share_pct,i.below_working_age_pct,i.above_working_age_pct,i.cpi_dec_dec_pct,i.fixed_basket_rub,i.fixed_basket_relative_rf_pct,i.grp_per_capita_rub,i.land_area_km2_2021,i.density_land_2021_person_km2,i.age_0_17_pct,i.age_65_plus_pct,i.cpi_annual_average_pct)))))
UNION ALL
SELECT 'treasury_totals', (NOT EXISTS (SELECT 1 FROM ods.treasury_current GROUP BY region_id,year HAVING count(*)<>15 OR sum(executed_rub) FILTER(WHERE section_code<>'TOTAL') IS DISTINCT FROM max(executed_rub) FILTER(WHERE section_code='TOTAL') OR sum(approved_rub) FILTER(WHERE section_code<>'TOTAL') IS DISTINCT FROM max(approved_rub) FILTER(WHERE section_code='TOTAL')))
) SELECT name, CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result FROM checks ORDER BY name;

SELECT source_system,count(*) AS batches,sum(input_rows) AS observations,sum(inserted_keys) AS initial_keys,sum(changed_keys) AS revisions,sum(unchanged_keys) AS unchanged FROM ods.processed_batch GROUP BY source_system ORDER BY source_system;
