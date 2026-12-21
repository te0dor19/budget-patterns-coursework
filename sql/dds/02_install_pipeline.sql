BEGIN;
SELECT pg_advisory_xact_lock(182026,2);
-- Match the selected observed version, not the current ODS version.
CREATE OR REPLACE VIEW dds.expected_budget AS
SELECT l.batch_id,h.region_id,h.year,1::smallint AS budget_type_id,h.section_code,h.executed_rub,h.approved_rub,h.execution_status,h.plan_status,h.version_id AS ods_version_id
FROM ods.treasury_lineage l JOIN ods.budget_expense_hist h USING(version_id)
JOIN ods.treasury_input i USING(batch_id,csv_row_number) JOIN ods.processed_batch p USING(batch_id)
WHERE ROW(h.region_id,h.year,h.section_code,h.section_label,h.executed_rub,h.approved_rub,h.execution_status,h.plan_status,h.source_report_date) IS NOT DISTINCT FROM ROW(i.region_id,i.year,i.section_code,i.section_label,i.executed_rub,i.approved_rub,i.execution_status,i.plan_status,i.source_report_date)
AND p.processed_at>=h.valid_from AND (h.valid_to IS NULL OR p.processed_at<h.valid_to);
CREATE OR REPLACE VIEW dds.expected_indicator AS
SELECT l.batch_id,h.region_id,h.year,d.indicator_id,v.source_value*d.conversion_factor AS value,
CASE WHEN v.source_value IS NULL THEN 'missing' ELSE 'reported' END AS value_status,h.version_id AS ods_version_id
FROM ods.rosstat_lineage l JOIN ods.regional_indicator_hist h USING(version_id)
JOIN ods.rosstat_input i USING(batch_id,csv_row_number) JOIN ods.processed_batch p USING(batch_id)
CROSS JOIN LATERAL (VALUES ('population_year_end_thousand',h.population_year_end_thousand),('population_annual_mean_thousand',h.population_annual_mean_thousand),('urban_share_pct',h.urban_share_pct),('below_working_age_pct',h.below_working_age_pct),('above_working_age_pct',h.above_working_age_pct),('cpi_dec_dec_pct',h.cpi_dec_dec_pct),('fixed_basket_rub',h.fixed_basket_rub),('fixed_basket_relative_rf_pct',h.fixed_basket_relative_rf_pct),('grp_per_capita_rub',h.grp_per_capita_rub),('land_area_km2_2021',h.land_area_km2_2021),('density_land_2021_person_km2',h.density_land_2021_person_km2),('age_0_17_pct',h.age_0_17_pct),('age_65_plus_pct',h.age_65_plus_pct),('cpi_annual_average_pct',h.cpi_annual_average_pct)) v(source_field,source_value)
JOIN dds.dim_indicator d ON d.source_field=v.source_field AND d.method_version='v1'
WHERE ROW(h.region_id,h.year,h.population_year_end_thousand,h.population_annual_mean_thousand,h.urban_share_pct,h.below_working_age_pct,h.above_working_age_pct,h.cpi_dec_dec_pct,h.fixed_basket_rub,h.fixed_basket_relative_rf_pct,h.grp_per_capita_rub,h.land_area_km2_2021,h.density_land_2021_person_km2,h.age_0_17_pct,h.age_65_plus_pct,h.cpi_annual_average_pct) IS NOT DISTINCT FROM ROW(i.region_id,i.year,i.population_year_end_thousand,i.population_annual_mean_thousand,i.urban_share_pct,i.below_working_age_pct,i.above_working_age_pct,i.cpi_dec_dec_pct,i.fixed_basket_rub,i.fixed_basket_relative_rf_pct,i.grp_per_capita_rub,i.land_area_km2_2021,i.density_land_2021_person_km2,i.age_0_17_pct,i.age_65_plus_pct,i.cpi_annual_average_pct)
AND p.processed_at>=h.valid_from AND (h.valid_to IS NULL OR p.processed_at<h.valid_to);
CREATE OR REPLACE VIEW dds.expected_scope AS
SELECT r.region_id,p.year,
CASE WHEN r.region_id='R033' THEN 'Sirius boundary unconfirmed' ELSE r.territory_scope END AS budget_scope,
CASE WHEN r.region_id='R033' THEN 'Rosstat includes Sirius risk; population values retained as reported' ELSE r.territory_scope END AS population_scope,
CASE WHEN r.region_id='R033' AND p.year=2021 THEN 'unknown' WHEN r.region_id='R033' THEN 'blocked' ELSE 'assumed_comparable' END AS cross_source_status,
CASE WHEN r.region_id='R033' THEN 'unknown' ELSE 'assumed_comparable' END AS structural_status,
CASE WHEN p.year=2021 THEN 'inapplicable' WHEN r.region_id='R033' AND p.year=2022 THEN 'blocked' WHEN r.region_id='R033' THEN 'unknown' ELSE 'assumed_comparable' END AS temporal_prev_status,
'docs/architecture/sirius_scope.md'::text AS evidence_ref,
CASE WHEN r.region_id='R033' THEN 'Sirius: no boundary correction; exclude from confirmed comparisons' ELSE 'Approved 85-region mapping; comparability assumed, not independently proven' END AS reason
FROM dds.dim_region r CROSS JOIN dds.dim_period p;
CREATE OR REPLACE VIEW dds.scope_guard AS
SELECT s.*, cross_source_status IN ('comparable','assumed_comparable') AS allow_cross_source,
structural_status IN ('comparable','assumed_comparable') AS allow_structural,
temporal_prev_status IN ('comparable','assumed_comparable') AS allow_temporal
FROM dds.region_period_scope s JOIN dds.load_run r USING(run_id) WHERE r.status='success';
CREATE OR REPLACE VIEW dds.latest_success_run AS SELECT * FROM dds.load_run WHERE status='success' ORDER BY run_id DESC LIMIT 1;
CREATE OR REPLACE VIEW dds.budget_lineage AS
SELECT f.*,l.batch_id AS observed_batch_id,l.csv_row_number AS observed_csv_row_number,h.origin_batch_id,h.origin_csv_row_number,b.file_sha256
FROM dds.fact_budget_expense f JOIN dds.load_run r USING(run_id) JOIN ods.budget_expense_hist h ON h.version_id=f.ods_version_id
JOIN ods.treasury_lineage l ON l.version_id=h.version_id AND l.batch_id=r.treasury_batch_id JOIN stage.load_batch b ON b.batch_id=l.batch_id WHERE r.status='success';
CREATE OR REPLACE VIEW dds.indicator_lineage AS
SELECT f.*,d.source_field,d.conversion_factor,l.batch_id AS observed_batch_id,l.csv_row_number AS observed_csv_row_number,h.origin_batch_id,h.origin_csv_row_number,b.file_sha256
FROM dds.fact_regional_indicator f JOIN dds.load_run r USING(run_id) JOIN dds.dim_indicator d USING(indicator_id) JOIN ods.regional_indicator_hist h ON h.version_id=f.ods_version_id
JOIN ods.rosstat_lineage l ON l.version_id=h.version_id AND l.batch_id=r.rosstat_batch_id JOIN stage.load_batch b ON b.batch_id=l.batch_id WHERE r.status='success';

CREATE OR REPLACE VIEW dds.ods_quality AS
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


CREATE OR REPLACE FUNCTION dds.validate_run(p_run_id bigint)
RETURNS TABLE(check_name text,passed boolean) LANGUAGE sql STABLE AS $$
WITH r AS (SELECT * FROM dds.load_run WHERE run_id=p_run_id),
b AS (SELECT region_id,year,budget_type_id,section_code,executed_rub,approved_rub,execution_status,plan_status,ods_version_id FROM dds.fact_budget_expense WHERE run_id=p_run_id),
i AS (SELECT region_id,year,indicator_id,value,value_status,ods_version_id FROM dds.fact_regional_indicator WHERE run_id=p_run_id),
s AS (SELECT region_id,year,budget_scope,population_scope,cross_source_status,structural_status,temporal_prev_status,evidence_ref,reason FROM dds.region_period_scope WHERE run_id=p_run_id),
eb AS (SELECT e.region_id,e.year,e.budget_type_id,e.section_code,e.executed_rub,e.approved_rub,e.execution_status,e.plan_status,e.ods_version_id FROM dds.expected_budget e JOIN r ON e.batch_id=r.treasury_batch_id),
ei AS (SELECT e.region_id,e.year,e.indicator_id,e.value,e.value_status,e.ods_version_id FROM dds.expected_indicator e JOIN r ON e.batch_id=r.rosstat_batch_id),
checks AS (
SELECT 'run_exists' AS name,(SELECT count(*) FROM r)=1 AS ok
UNION ALL SELECT '17_physical_tables',(SELECT count(*) FROM information_schema.tables WHERE table_schema='dds' AND table_type='BASE TABLE')=17
UNION ALL SELECT 'districts_8',(SELECT count(*) FROM dds.dim_federal_district)=8
UNION ALL SELECT 'regions_85',(SELECT count(*) FROM dds.dim_region)=85
UNION ALL SELECT 'region_mapping_exact',NOT EXISTS(SELECT region_id,region_name,federal_district,territory_scope FROM ods.region EXCEPT SELECT d.region_id,d.region_name,f.district_name,d.territory_scope FROM dds.dim_region d JOIN dds.dim_federal_district f USING(district_id))
UNION ALL SELECT 'periods_4',(SELECT count(*) FROM dds.dim_period)=4
UNION ALL SELECT 'budget_type',(SELECT count(*) FROM dds.dim_budget_type WHERE budget_type_id=1 AND budget_type_code='CONSOLIDATED_NO_TGF' AND NOT includes_territorial_funds)=1 AND (SELECT count(*) FROM dds.dim_budget_type)=1
UNION ALL SELECT 'sections_15',(SELECT count(*) FROM dds.dim_budget_section)=15
UNION ALL SELECT 'indicators_14',(SELECT count(*) FROM dds.dim_indicator WHERE method_version='v1')=14
UNION ALL SELECT 'budget_counts',(SELECT count(*) FROM b)=5100 AND (SELECT count(*) FROM eb)=5100
UNION ALL SELECT 'indicator_counts',(SELECT count(*) FROM i)=4760 AND (SELECT count(*) FROM ei)=4760
UNION ALL SELECT 'budget_grid',NOT EXISTS(SELECT region_id,year,budget_type_id,section_code FROM dds.dim_region CROSS JOIN dds.dim_period CROSS JOIN dds.dim_budget_type CROSS JOIN dds.dim_budget_section EXCEPT SELECT region_id,year,budget_type_id,section_code FROM b)
UNION ALL SELECT 'indicator_grid',NOT EXISTS(SELECT region_id,year,indicator_id FROM dds.dim_region CROSS JOIN dds.dim_period CROSS JOIN dds.dim_indicator WHERE method_version='v1' EXCEPT SELECT region_id,year,indicator_id FROM i)
UNION ALL SELECT 'budget_lineage_payload',NOT EXISTS(SELECT * FROM b EXCEPT SELECT * FROM eb) AND NOT EXISTS(SELECT * FROM eb EXCEPT SELECT * FROM b)
UNION ALL SELECT 'indicator_lineage_payload_null_units',NOT EXISTS(SELECT * FROM i EXCEPT SELECT * FROM ei) AND NOT EXISTS(SELECT * FROM ei EXCEPT SELECT * FROM i)
UNION ALL SELECT 'budget_totals_680',NOT EXISTS(SELECT 1 FROM b GROUP BY region_id,year HAVING count(*)<>15 OR sum(executed_rub) FILTER(WHERE section_code<>'TOTAL') IS DISTINCT FROM max(executed_rub) FILTER(WHERE section_code='TOTAL') OR sum(approved_rub) FILTER(WHERE section_code<>'TOTAL') IS DISTINCT FROM max(approved_rub) FILTER(WHERE section_code='TOTAL'))
UNION ALL SELECT 'scope_340',(SELECT count(*) FROM s)=340
UNION ALL SELECT 'scope_policy_exact',NOT EXISTS(SELECT * FROM s EXCEPT SELECT * FROM dds.expected_scope) AND NOT EXISTS(SELECT * FROM dds.expected_scope EXCEPT SELECT * FROM s)
UNION ALL SELECT 'sirius_blocked', (SELECT count(*) FROM s WHERE region_id='R033' AND cross_source_status NOT IN ('comparable','assumed_comparable') AND structural_status='unknown')=4
UNION ALL SELECT 'territory_exclusions',(SELECT count(*) FROM dds.dim_region WHERE territory_scope='excludes_autonomous_okrugs' AND region_id IN ('R022','R063'))=2
UNION ALL SELECT 'treasury_stage_quality',EXISTS(SELECT 1 FROM r JOIN stage.treasury_quality q ON q.batch_id=r.treasury_batch_id WHERE q.passed)
UNION ALL SELECT 'rosstat_stage_quality',EXISTS(SELECT 1 FROM r JOIN stage.rosstat_quality q ON q.batch_id=r.rosstat_batch_id WHERE q.passed)
)
SELECT name,ok FROM checks;
$$;
-- SHA256 of installed transformation definitions; field transform_commit is a content fingerprint,
-- not a claimed Git SHA. Explicit contract/policy and catalog digest are separate.
CREATE OR REPLACE FUNCTION dds.apply_snapshot(p_treasury_batch_id bigint,p_rosstat_batch_id bigint)
RETURNS TABLE(result text,snapshot_id bigint,budget_rows bigint,indicator_rows bigint,scope_rows bigint)
LANGUAGE plpgsql AS $$
DECLARE v_id bigint; v_code text; v_config text; v_bad text;
BEGIN
 PERFORM pg_advisory_xact_lock(182026,2);
 IF (SELECT count(*) FROM dds.ods_quality q WHERE q.result='PASS')<>19 OR EXISTS(SELECT 1 FROM dds.ods_quality q WHERE q.result<>'PASS') THEN RAISE EXCEPTION 'ODS quality gate failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM ods.processed_batch p JOIN stage.load_batch b USING(batch_id) JOIN stage.treasury_quality q USING(batch_id) WHERE p.batch_id=p_treasury_batch_id AND p.source_system='treasury' AND b.source_system='treasury' AND b.status='success' AND b.rows_loaded=5100 AND p.input_rows=5100 AND b.file_sha256 ~ '^[0-9a-f]{64}$' AND q.passed)
 OR NOT EXISTS(SELECT 1 FROM ods.processed_batch p JOIN stage.load_batch b USING(batch_id) JOIN stage.rosstat_quality q USING(batch_id) WHERE p.batch_id=p_rosstat_batch_id AND p.source_system='rosstat' AND b.source_system='rosstat' AND b.status='success' AND b.rows_loaded=340 AND p.input_rows=340 AND b.file_sha256 ~ '^[0-9a-f]{64}$' AND q.passed)
 THEN RAISE EXCEPTION 'Invalid selected source pair'; END IF;
 v_code:=encode(sha256(convert_to(pg_get_functiondef('dds.apply_snapshot(bigint,bigint)'::regprocedure)||pg_get_functiondef('dds.validate_run(bigint)'::regprocedure)||pg_get_viewdef('dds.expected_budget'::regclass)||pg_get_viewdef('dds.expected_indicator'::regclass)||pg_get_viewdef('dds.expected_scope'::regclass),'UTF8')),'hex');
 v_config:=encode(sha256(convert_to(jsonb_build_object('contract','dds-v1','scope','sirius-v1','indicator_catalog',(SELECT jsonb_agg(to_jsonb(d) ORDER BY indicator_id) FROM dds.dim_indicator d),'budget_type',1)::text,'UTF8')),'hex');
 SELECT run_id INTO v_id FROM dds.load_run WHERE treasury_batch_id=p_treasury_batch_id AND rosstat_batch_id=p_rosstat_batch_id AND contract_version='dds-v1' AND scope_policy_version='sirius-v1' AND transform_commit=v_code AND config_sha256=v_config AND status='success';
 IF FOUND THEN
   IF EXISTS(SELECT 1 FROM dds.validate_run(v_id) WHERE passed IS NOT TRUE) THEN RAISE EXCEPTION 'Existing snapshot failed validation'; END IF;
   RETURN QUERY SELECT 'SKIPPED'::text,v_id,5100::bigint,4760::bigint,340::bigint; RETURN;
 END IF;
 INSERT INTO dds.load_run(treasury_batch_id,rosstat_batch_id,contract_version,transform_commit,scope_policy_version,config_sha256,status)
 VALUES(p_treasury_batch_id,p_rosstat_batch_id,'dds-v1',v_code,'sirius-v1',v_config,'building') RETURNING run_id INTO v_id;
 INSERT INTO dds.fact_budget_expense SELECT v_id,region_id,year,budget_type_id,section_code,executed_rub,approved_rub,execution_status,plan_status,ods_version_id FROM dds.expected_budget WHERE batch_id=p_treasury_batch_id;
 INSERT INTO dds.fact_regional_indicator SELECT v_id,region_id,year,indicator_id,value,value_status,ods_version_id FROM dds.expected_indicator WHERE batch_id=p_rosstat_batch_id;
 INSERT INTO dds.region_period_scope SELECT v_id,* FROM dds.expected_scope;
 SELECT string_agg(check_name,', ') INTO v_bad FROM dds.validate_run(v_id) WHERE passed IS NOT TRUE;
 IF v_bad IS NOT NULL THEN RAISE EXCEPTION 'DDS quality failed: %',v_bad; END IF;
 UPDATE dds.load_run SET status='success',completed_at=clock_timestamp() WHERE run_id=v_id;
 RETURN QUERY SELECT 'LOADED'::text,v_id,5100::bigint,4760::bigint,340::bigint;
END $$;
CREATE OR REPLACE FUNCTION dds.guard_run() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' THEN IF NEW.status<>'building' THEN RAISE EXCEPTION 'Run must start building'; END IF; RETURN NEW; END IF;
 IF OLD.status<>'building' THEN RAISE EXCEPTION 'Terminal snapshot is immutable'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF ROW(NEW.run_id,NEW.treasury_batch_id,NEW.rosstat_batch_id,NEW.contract_version,NEW.transform_commit,NEW.scope_policy_version,NEW.config_sha256,NEW.started_at) IS DISTINCT FROM ROW(OLD.run_id,OLD.treasury_batch_id,OLD.rosstat_batch_id,OLD.contract_version,OLD.transform_commit,OLD.scope_policy_version,OLD.config_sha256,OLD.started_at) THEN RAISE EXCEPTION 'Run identity immutable'; END IF;
 IF NEW.status='success' AND EXISTS(SELECT 1 FROM dds.validate_run(OLD.run_id) WHERE passed IS NOT TRUE) THEN RAISE EXCEPTION 'Snapshot validation failed'; END IF;
 RETURN NEW;
END $$;
CREATE OR REPLACE FUNCTION dds.guard_model() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.model_status<>'building' OR NOT EXISTS(SELECT 1 FROM dds.load_run WHERE run_id=NEW.run_id AND status='success') THEN RAISE EXCEPTION 'Model requires success snapshot and building state'; END IF;
  RETURN NEW;
 END IF;
 IF OLD.model_status<>'building' THEN RAISE EXCEPTION 'Terminal model is immutable'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF NEW.model_id<>OLD.model_id OR NEW.run_id<>OLD.run_id THEN RAISE EXCEPTION 'Model identity immutable'; END IF;
 IF NEW.model_status='fitted' THEN
  IF (SELECT count(*) FROM dds.region_cluster WHERE model_id=NEW.model_id)<>85
  OR NOT EXISTS(SELECT 1 FROM dds.model_feature WHERE model_id=NEW.model_id)
  OR NOT EXISTS(SELECT 1 FROM dds.region_cluster WHERE model_id=NEW.model_id AND assignment_status='assigned')
  OR EXISTS(SELECT 1 FROM dds.region_cluster a CROSS JOIN dds.model_feature f WHERE a.model_id=NEW.model_id AND f.model_id=NEW.model_id AND NOT EXISTS(SELECT 1 FROM dds.model_feature_value v WHERE v.model_id=a.model_id AND v.region_id=a.region_id AND v.feature_no=f.feature_no))
  OR EXISTS(SELECT 1 FROM dds.region_cluster a JOIN dds.model_feature_value v USING(model_id,region_id) WHERE a.model_id=NEW.model_id AND a.assignment_status='assigned' AND v.value_status NOT IN ('observed','imputed'))
  THEN RAISE EXCEPTION 'Fitted model incomplete'; END IF;
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS guard_model ON dds.clustering_model;
CREATE TRIGGER guard_model BEFORE INSERT OR UPDATE OR DELETE ON dds.clustering_model FOR EACH ROW EXECUTE FUNCTION dds.guard_model();
CREATE OR REPLACE FUNCTION dds.guard_model_child() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE st text;
BEGIN
 IF TG_OP<>'INSERT' THEN SELECT model_status INTO st FROM dds.clustering_model WHERE model_id=OLD.model_id FOR UPDATE; IF st IS DISTINCT FROM 'building' THEN RAISE EXCEPTION 'Terminal model immutable'; END IF; END IF;
 IF TG_OP<>'DELETE' THEN SELECT model_status INTO st FROM dds.clustering_model WHERE model_id=NEW.model_id FOR UPDATE; IF st IS DISTINCT FROM 'building' THEN RAISE EXCEPTION 'Model must be building'; END IF; RETURN NEW; END IF;
 RETURN OLD;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['model_feature','cluster','region_cluster','model_feature_value','cluster_centroid'] LOOP
 EXECUTE format('DROP TRIGGER IF EXISTS guard_model_child ON dds.%I',t);
 EXECUTE format('CREATE TRIGGER guard_model_child BEFORE INSERT OR UPDATE OR DELETE ON dds.%I FOR EACH ROW EXECUTE FUNCTION dds.guard_model_child()',t);
 END LOOP;
END $$;
COMMIT;
