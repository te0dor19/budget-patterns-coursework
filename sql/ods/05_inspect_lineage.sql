-- Current budget facts (TOTAL is a control row, not another functional section).
SELECT * FROM ods.treasury_current WHERE region_id='R001' AND year=2024 ORDER BY section_code;
SELECT * FROM ods.rosstat_current WHERE region_id='R001' ORDER BY year;
-- Every observation, including unchanged snapshots, points to its version and source.
SELECT h.region_id,h.year,h.section_code,h.version_id,h.valid_from,h.valid_to,
       l.batch_id,l.csv_row_number,b.file_sha256,r.source_archive,r.source_inner_archive,
       r.source_file,r.source_sheet,r.source_row,r.execution_column,r.plan_column,r.source_sha256
FROM ods.budget_expense_hist h JOIN ods.treasury_lineage l USING(version_id)
JOIN stage.treasury_raw r USING(batch_id,csv_row_number)
JOIN stage.load_batch b USING(batch_id)
WHERE h.region_id='R001' AND h.year=2024 AND h.section_code='0700'
ORDER BY l.batch_id;
SELECT h.region_id,h.year,h.version_id,h.valid_from,h.valid_to,l.batch_id,l.csv_row_number,
       b.source_file,b.file_sha256,r.region AS original_region
FROM ods.regional_indicator_hist h JOIN ods.rosstat_lineage l USING(version_id)
JOIN stage.rosstat_raw r USING(batch_id,csv_row_number) JOIN stage.load_batch b USING(batch_id)
WHERE h.region_id='R001' AND h.year=2024 ORDER BY l.batch_id;
