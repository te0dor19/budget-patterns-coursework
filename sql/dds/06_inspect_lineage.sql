SELECT v.* FROM dds.budget_lineage v JOIN dds.latest_success_run r USING(run_id)
ORDER BY v.region_id,v.year,v.section_code LIMIT 15;
SELECT v.* FROM dds.indicator_lineage v JOIN dds.latest_success_run r USING(run_id)
ORDER BY v.region_id,v.year,v.indicator_id LIMIT 14;
SELECT table_name FROM information_schema.tables WHERE table_schema='dds' AND table_type='BASE TABLE' ORDER BY table_name;
SELECT * FROM dds.latest_success_run;
