BEGIN;
SELECT pg_advisory_xact_lock(182026,2);
CREATE SCHEMA IF NOT EXISTS dds;
CREATE TABLE IF NOT EXISTS dds.dim_federal_district (
 district_id smallint PRIMARY KEY, district_name text NOT NULL UNIQUE);
CREATE TABLE IF NOT EXISTS dds.dim_region (
 region_id text PRIMARY KEY REFERENCES ods.region, region_name text NOT NULL UNIQUE,
 district_id smallint NOT NULL REFERENCES dds.dim_federal_district, territory_scope text NOT NULL CHECK(territory_scope IN ('subject','excludes_autonomous_okrugs')));
CREATE TABLE IF NOT EXISTS dds.dim_period (
 year smallint PRIMARY KEY CHECK(year BETWEEN 2021 AND 2024), period_start date NOT NULL, period_end date NOT NULL, report_date date NOT NULL,
 CHECK(period_start=make_date(year,1,1) AND period_end=make_date(year,12,31) AND report_date=make_date(year+1,1,1)));
CREATE TABLE IF NOT EXISTS dds.dim_budget_type (
 budget_type_id smallint PRIMARY KEY, budget_type_code text NOT NULL UNIQUE, name text NOT NULL, includes_territorial_funds boolean NOT NULL CHECK(NOT includes_territorial_funds), description text NOT NULL);
CREATE TABLE IF NOT EXISTS dds.dim_budget_section (
 section_code text PRIMARY KEY, section_name text NOT NULL, parent_section_code text REFERENCES dds.dim_budget_section, is_total boolean NOT NULL, sort_order smallint NOT NULL UNIQUE,
 CHECK((section_code='TOTAL' AND is_total AND parent_section_code IS NULL) OR (section_code ~ '^(0[1-9]|1[0-4])00$' AND NOT is_total AND parent_section_code IS NOT DISTINCT FROM 'TOTAL')));
CREATE TABLE IF NOT EXISTS dds.dim_unit (
 unit_id smallint PRIMARY KEY, unit_code text NOT NULL UNIQUE, symbol text NOT NULL, definition text NOT NULL);
CREATE TABLE IF NOT EXISTS dds.dim_indicator (
 indicator_id smallint PRIMARY KEY, indicator_code text NOT NULL, label text NOT NULL,
 unit_id smallint NOT NULL REFERENCES dds.dim_unit, source_unit_id smallint NOT NULL REFERENCES dds.dim_unit,
 source_field text NOT NULL, conversion_factor numeric NOT NULL CHECK(conversion_factor>0),
 observation_basis text NOT NULL, method_text text NOT NULL, source_locator text NOT NULL, data_kind text NOT NULL CHECK(data_kind IN ('published','derived')), method_version text NOT NULL,
 UNIQUE(indicator_code,method_version), UNIQUE(source_field,method_version));
CREATE TABLE IF NOT EXISTS dds.load_run (
 run_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 treasury_batch_id bigint NOT NULL REFERENCES ods.processed_batch, rosstat_batch_id bigint NOT NULL REFERENCES ods.processed_batch,
 contract_version text NOT NULL, transform_commit text NOT NULL, scope_policy_version text NOT NULL,
 config_sha256 text NOT NULL CHECK(config_sha256 ~ '^[0-9a-f]{64}$'), started_at timestamptz NOT NULL DEFAULT clock_timestamp(), completed_at timestamptz,
 status text NOT NULL CHECK(status IN ('building','success','failed')), failure_reason text,
 CHECK(treasury_batch_id<>rosstat_batch_id), CHECK((status='building')=(completed_at IS NULL)), CHECK((status='failed')=(failure_reason IS NOT NULL)));
CREATE UNIQUE INDEX IF NOT EXISTS load_run_success_uq ON dds.load_run(treasury_batch_id,rosstat_batch_id,contract_version,transform_commit,scope_policy_version,config_sha256) WHERE status='success';
CREATE TABLE IF NOT EXISTS dds.fact_budget_expense (
 run_id bigint NOT NULL REFERENCES dds.load_run, region_id text NOT NULL REFERENCES dds.dim_region, year smallint NOT NULL REFERENCES dds.dim_period,
 budget_type_id smallint NOT NULL REFERENCES dds.dim_budget_type, section_code text NOT NULL REFERENCES dds.dim_budget_section,
 executed_rub numeric(20,2), approved_rub numeric(20,2), execution_status text NOT NULL CHECK(execution_status IN ('reported','blank','absent_row')), plan_status text NOT NULL CHECK(plan_status IN ('reported','blank','absent_row')),
 ods_version_id bigint NOT NULL REFERENCES ods.budget_expense_hist(version_id),
 PRIMARY KEY(run_id,region_id,year,budget_type_id,section_code), UNIQUE(run_id,ods_version_id),
 CHECK((executed_rub IS NOT NULL)=(execution_status='reported')), CHECK((approved_rub IS NOT NULL)=(plan_status='reported')));
CREATE TABLE IF NOT EXISTS dds.fact_regional_indicator (
 run_id bigint NOT NULL REFERENCES dds.load_run, region_id text NOT NULL REFERENCES dds.dim_region, year smallint NOT NULL REFERENCES dds.dim_period,
 indicator_id smallint NOT NULL REFERENCES dds.dim_indicator, value numeric, value_status text NOT NULL CHECK(value_status IN ('reported','missing')),
 ods_version_id bigint NOT NULL REFERENCES ods.regional_indicator_hist(version_id),
 PRIMARY KEY(run_id,region_id,year,indicator_id), UNIQUE(run_id,ods_version_id,indicator_id), CHECK((value IS NOT NULL)=(value_status='reported')));
CREATE TABLE IF NOT EXISTS dds.region_period_scope (
 run_id bigint NOT NULL REFERENCES dds.load_run, region_id text NOT NULL REFERENCES dds.dim_region, year smallint NOT NULL REFERENCES dds.dim_period,
 budget_scope text NOT NULL, population_scope text NOT NULL, cross_source_status text NOT NULL, structural_status text NOT NULL, temporal_prev_status text NOT NULL,
 evidence_ref text NOT NULL, reason text NOT NULL, PRIMARY KEY(run_id,region_id,year),
 CHECK(cross_source_status IN ('comparable','assumed_comparable','unknown','blocked','inapplicable')),
 CHECK(structural_status IN ('comparable','assumed_comparable','unknown','blocked','inapplicable')),
 CHECK(temporal_prev_status IN ('comparable','assumed_comparable','unknown','blocked','inapplicable')),
 CHECK((year=2021)=(temporal_prev_status='inapplicable')));
CREATE TABLE IF NOT EXISTS dds.clustering_model (
 model_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, run_id bigint NOT NULL REFERENCES dds.load_run, base_year smallint NOT NULL REFERENCES dds.dim_period,
 model_code text NOT NULL, algorithm text NOT NULL, algorithm_params jsonb NOT NULL, random_seed integer, missing_policy text NOT NULL, feature_spec_version text NOT NULL,
 code_commit text NOT NULL, environment_sha256 text NOT NULL CHECK(environment_sha256 ~ '^[0-9a-f]{64}$'), model_config_sha256 text NOT NULL CHECK(model_config_sha256 ~ '^[0-9a-f]{64}$'),
 trained_at timestamptz NOT NULL, model_status text NOT NULL CHECK(model_status IN ('building','fitted','failed')), validation_metrics jsonb NOT NULL, model_artifact_sha256 text CHECK(model_artifact_sha256 ~ '^[0-9a-f]{64}$'));
CREATE UNIQUE INDEX IF NOT EXISTS clustering_model_fitted_uq ON dds.clustering_model(run_id,model_config_sha256,code_commit,environment_sha256) WHERE model_status='fitted';
CREATE TABLE IF NOT EXISTS dds.model_feature (
 model_id bigint REFERENCES dds.clustering_model, feature_no smallint CHECK(feature_no>0), indicator_id smallint NOT NULL REFERENCES dds.dim_indicator, transform_code text NOT NULL, transform_params jsonb NOT NULL, scaling_method text NOT NULL, center numeric, scale numeric CHECK(scale>0),
 PRIMARY KEY(model_id,feature_no), UNIQUE(model_id,indicator_id,transform_code));
CREATE TABLE IF NOT EXISTS dds.cluster (
 model_id bigint REFERENCES dds.clustering_model, cluster_no smallint, cluster_name text NOT NULL, description text NOT NULL,
 PRIMARY KEY(model_id,cluster_no), UNIQUE(model_id,cluster_name));
CREATE TABLE IF NOT EXISTS dds.region_cluster (
 model_id bigint REFERENCES dds.clustering_model, region_id text REFERENCES dds.dim_region, cluster_no smallint,
 assignment_status text NOT NULL CHECK(assignment_status IN ('assigned','excluded')), distance numeric CHECK(distance>=0), reason text,
 PRIMARY KEY(model_id,region_id), FOREIGN KEY(model_id,cluster_no) REFERENCES dds.cluster,
 CHECK((cluster_no IS NOT NULL)=(assignment_status='assigned')), CHECK(assignment_status<>'excluded' OR reason IS NOT NULL));
CREATE TABLE IF NOT EXISTS dds.model_feature_value (
 model_id bigint, region_id text, feature_no smallint, transformed_value numeric, standardized_value numeric,
 value_status text NOT NULL CHECK(value_status IN ('observed','imputed','missing','excluded')), reason text,
 PRIMARY KEY(model_id,region_id,feature_no), FOREIGN KEY(model_id,region_id) REFERENCES dds.region_cluster, FOREIGN KEY(model_id,feature_no) REFERENCES dds.model_feature,
 CHECK(value_status NOT IN ('observed','imputed') OR (transformed_value IS NOT NULL AND standardized_value IS NOT NULL)),
 CHECK(value_status NOT IN ('imputed','missing','excluded') OR reason IS NOT NULL));
CREATE TABLE IF NOT EXISTS dds.cluster_centroid (
 model_id bigint, cluster_no smallint, feature_no smallint, centroid_value numeric NOT NULL,
 PRIMARY KEY(model_id,cluster_no,feature_no), FOREIGN KEY(model_id,cluster_no) REFERENCES dds.cluster, FOREIGN KEY(model_id,feature_no) REFERENCES dds.model_feature);
CREATE TEMP TABLE seed_dim_federal_district (LIKE dds.dim_federal_district) ON COMMIT DROP;
INSERT INTO seed_dim_federal_district SELECT row_number() OVER(ORDER BY federal_district COLLATE "C")::smallint,federal_district FROM (SELECT DISTINCT federal_district FROM ods.region) x;
INSERT INTO dds.dim_federal_district SELECT * FROM seed_dim_federal_district WHERE true ON CONFLICT DO NOTHING;
DO $$ BEGIN IF EXISTS(SELECT * FROM seed_dim_federal_district EXCEPT SELECT * FROM dds.dim_federal_district) OR EXISTS(SELECT * FROM dds.dim_federal_district EXCEPT SELECT * FROM seed_dim_federal_district) THEN RAISE EXCEPTION 'Catalog mismatch: dim_federal_district'; END IF; END $$;
CREATE TEMP TABLE seed_dim_region (LIKE dds.dim_region) ON COMMIT DROP;
INSERT INTO seed_dim_region SELECT r.region_id,r.region_name,d.district_id,r.territory_scope FROM ods.region r JOIN dds.dim_federal_district d ON d.district_name=r.federal_district;
INSERT INTO dds.dim_region SELECT * FROM seed_dim_region WHERE true ON CONFLICT DO NOTHING;
DO $$ BEGIN IF EXISTS(SELECT * FROM seed_dim_region EXCEPT SELECT * FROM dds.dim_region) OR EXISTS(SELECT * FROM dds.dim_region EXCEPT SELECT * FROM seed_dim_region) THEN RAISE EXCEPTION 'Catalog mismatch: dim_region'; END IF; END $$;
CREATE TEMP TABLE seed_dim_period (LIKE dds.dim_period) ON COMMIT DROP;
INSERT INTO seed_dim_period SELECT y::smallint,make_date(y,1,1),make_date(y,12,31),make_date(y+1,1,1) FROM generate_series(2021,2024) y;
INSERT INTO dds.dim_period SELECT * FROM seed_dim_period WHERE true ON CONFLICT DO NOTHING;
DO $$ BEGIN IF EXISTS(SELECT * FROM seed_dim_period EXCEPT SELECT * FROM dds.dim_period) OR EXISTS(SELECT * FROM dds.dim_period EXCEPT SELECT * FROM seed_dim_period) THEN RAISE EXCEPTION 'Catalog mismatch: dim_period'; END IF; END $$;
CREATE TEMP TABLE seed_dim_budget_type (LIKE dds.dim_budget_type) ON COMMIT DROP;
INSERT INTO seed_dim_budget_type VALUES
(1,'CONSOLIDATED_NO_TGF','Консолидированный бюджет субъекта',false,'Исполнение без ТГВФ');
INSERT INTO dds.dim_budget_type SELECT * FROM seed_dim_budget_type WHERE true ON CONFLICT DO NOTHING;
DO $$ BEGIN IF EXISTS(SELECT * FROM seed_dim_budget_type EXCEPT SELECT * FROM dds.dim_budget_type) OR EXISTS(SELECT * FROM dds.dim_budget_type EXCEPT SELECT * FROM seed_dim_budget_type) THEN RAISE EXCEPTION 'Catalog mismatch: dim_budget_type'; END IF; END $$;
CREATE TEMP TABLE seed_dim_budget_section (LIKE dds.dim_budget_section) ON COMMIT DROP;
INSERT INTO seed_dim_budget_section VALUES
('TOTAL','Расходы бюджета - всего',NULL,true,0),
('0100','Общегосударственные вопросы','TOTAL',false,1),
('0200','Национальная оборона','TOTAL',false,2),
('0300','Национальная безопасность и правоохранительная деятельность','TOTAL',false,3),
('0400','Национальная экономика','TOTAL',false,4),
('0500','Жилищно-коммунальное хозяйство','TOTAL',false,5),
('0600','Охрана окружающей среды','TOTAL',false,6),
('0700','Образование','TOTAL',false,7),
('0800','Культура, кинематография','TOTAL',false,8),
('0900','Здравоохранение','TOTAL',false,9),
('1000','Социальная политика','TOTAL',false,10),
('1100','Физическая культура и спорт','TOTAL',false,11),
('1200','Средства массовой информации','TOTAL',false,12),
('1300','Обслуживание государственного (муниципального) долга','TOTAL',false,13),
('1400','Межбюджетные трансферты общего характера бюджетам бюджетной системы Российской Федерации','TOTAL',false,14);
INSERT INTO dds.dim_budget_section SELECT * FROM seed_dim_budget_section WHERE true ON CONFLICT DO NOTHING;
DO $$ BEGIN IF EXISTS(SELECT * FROM seed_dim_budget_section EXCEPT SELECT * FROM dds.dim_budget_section) OR EXISTS(SELECT * FROM dds.dim_budget_section EXCEPT SELECT * FROM seed_dim_budget_section) THEN RAISE EXCEPTION 'Catalog mismatch: dim_budget_section'; END IF; END $$;
CREATE TEMP TABLE seed_dim_unit (LIKE dds.dim_unit) ON COMMIT DROP;
INSERT INTO seed_dim_unit VALUES
(1,'RUB','руб.','Рубли'),
(2,'PERSON','чел.','Человек'),
(3,'THOUSAND_PERSON','тыс. чел.','Тысяча человек'),
(4,'PCT_SHARE','%','Доля'),
(5,'PCT_INDEX','%','Индекс, база 100'),
(6,'PCT_RF','%','Отношение к РФ'),
(7,'RUB_PER_PERSON','руб./чел.','Рубли на человека'),
(8,'KM2','км²','Площадь'),
(9,'PERSON_PER_KM2','чел./км²','Плотность');
INSERT INTO dds.dim_unit SELECT * FROM seed_dim_unit WHERE true ON CONFLICT DO NOTHING;
DO $$ BEGIN IF EXISTS(SELECT * FROM seed_dim_unit EXCEPT SELECT * FROM dds.dim_unit) OR EXISTS(SELECT * FROM dds.dim_unit EXCEPT SELECT * FROM seed_dim_unit) THEN RAISE EXCEPTION 'Catalog mismatch: dim_unit'; END IF; END $$;
CREATE TEMP TABLE seed_dim_indicator (LIKE dds.dim_indicator) ON COMMIT DROP;
INSERT INTO seed_dim_indicator VALUES
(1,'population_year_end_thousand','Численность населения на конец года',2,3,'population_year_end_thousand',1000,'end_year','Исходное значение × 1000; NULL сохраняется','ods.regional_indicator_hist.population_year_end_thousand','published','v1'),
(2,'population_annual_mean_thousand','Среднегодовая численность',2,3,'population_annual_mean_thousand',1000,'annual_mean','Исходное значение × 1000; NULL сохраняется','ods.regional_indicator_hist.population_annual_mean_thousand','published','v1'),
(3,'urban_share_pct','Доля городского населения',4,4,'urban_share_pct',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.urban_share_pct','published','v1'),
(4,'below_working_age_pct','Доля населения моложе трудоспособного возраста',4,4,'below_working_age_pct',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.below_working_age_pct','published','v1'),
(5,'above_working_age_pct','Доля населения старше трудоспособного возраста',4,4,'above_working_age_pct',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.above_working_age_pct','published','v1'),
(6,'cpi_dec_dec_pct','ИПЦ декабрь к декабрю',5,5,'cpi_dec_dec_pct',1,'dec_dec','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.cpi_dec_dec_pct','published','v1'),
(7,'fixed_basket_rub','Стоимость фиксированного набора',1,1,'fixed_basket_rub',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.fixed_basket_rub','published','v1'),
(8,'fixed_basket_relative_rf_pct','Стоимость набора к РФ',6,6,'fixed_basket_relative_rf_pct',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.fixed_basket_relative_rf_pct','published','v1'),
(9,'grp_per_capita_rub','ВРП на душу',7,7,'grp_per_capita_rub',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.grp_per_capita_rub','published','v1'),
(10,'land_area_km2_2021','Площадь территории (2021)',8,8,'land_area_km2_2021',1,'fixed_2021','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.land_area_km2_2021','published','v1'),
(11,'density_land_2021_person_km2','Плотность на площадь 2021',9,9,'density_land_2021_person_km2',1,'annual_2021_area','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.density_land_2021_person_km2','derived','v1'),
(12,'age_0_17_pct','Доля возраста 0–17',4,4,'age_0_17_pct',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.age_0_17_pct','published','v1'),
(13,'age_65_plus_pct','Доля возраста 65+',4,4,'age_65_plus_pct',1,'annual','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.age_65_plus_pct','published','v1'),
(14,'cpi_annual_average_pct','Среднегодовой ИПЦ',5,5,'cpi_annual_average_pct',1,'annual_average','Исходное значение без перерасчета; NULL сохраняется','ods.regional_indicator_hist.cpi_annual_average_pct','published','v1');
INSERT INTO dds.dim_indicator SELECT * FROM seed_dim_indicator WHERE true ON CONFLICT DO NOTHING;
DO $$ BEGIN IF EXISTS(SELECT * FROM seed_dim_indicator EXCEPT SELECT * FROM dds.dim_indicator) OR EXISTS(SELECT * FROM dds.dim_indicator EXCEPT SELECT * FROM seed_dim_indicator) THEN RAISE EXCEPTION 'Catalog mismatch: dim_indicator'; END IF; END $$;

-- Freeze contract catalogs; INSERT only via future explicit migration.
CREATE OR REPLACE FUNCTION dds.reject_catalog_change() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Frozen DDS catalog: %',TG_TABLE_NAME; END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['dim_federal_district','dim_region','dim_period','dim_budget_type','dim_budget_section','dim_unit','dim_indicator'] LOOP
 EXECUTE format('DROP TRIGGER IF EXISTS freeze_catalog ON dds.%I',t);
 EXECUTE format('DROP TRIGGER IF EXISTS freeze_catalog_insert ON dds.%I',t);
 EXECUTE format('CREATE TRIGGER freeze_catalog_insert AFTER INSERT ON dds.%I FOR EACH ROW EXECUTE FUNCTION dds.reject_catalog_change()',t);
 EXECUTE format('CREATE TRIGGER freeze_catalog BEFORE UPDATE OR DELETE OR TRUNCATE ON dds.%I FOR EACH STATEMENT EXECUTE FUNCTION dds.reject_catalog_change()',t);
 END LOOP;
END $$;
DO $install$ BEGIN IF to_regprocedure('dds.guard_run()') IS NULL THEN
 EXECUTE $function$
CREATE OR REPLACE FUNCTION dds.guard_run() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' THEN IF NEW.status<>'building' THEN RAISE EXCEPTION 'Run must start building'; END IF; RETURN NEW; END IF;
 IF OLD.status<>'building' THEN RAISE EXCEPTION 'Terminal snapshot is immutable'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF ROW(NEW.run_id,NEW.treasury_batch_id,NEW.rosstat_batch_id,NEW.contract_version,NEW.transform_commit,NEW.scope_policy_version,NEW.config_sha256,NEW.started_at) IS DISTINCT FROM ROW(OLD.run_id,OLD.treasury_batch_id,OLD.rosstat_batch_id,OLD.contract_version,OLD.transform_commit,OLD.scope_policy_version,OLD.config_sha256,OLD.started_at) THEN RAISE EXCEPTION 'Run identity immutable'; END IF;
 RETURN NEW;
END $$;
$function$; END IF; END $install$;
DROP TRIGGER IF EXISTS guard_run ON dds.load_run;
CREATE TRIGGER guard_run BEFORE INSERT OR UPDATE OR DELETE ON dds.load_run FOR EACH ROW EXECUTE FUNCTION dds.guard_run();
CREATE OR REPLACE FUNCTION dds.guard_snapshot_child() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE st text;
BEGIN
 IF TG_OP<>'INSERT' THEN SELECT status INTO st FROM dds.load_run WHERE run_id=OLD.run_id FOR UPDATE; IF st IS DISTINCT FROM 'building' THEN RAISE EXCEPTION 'Historical snapshot is immutable'; END IF; END IF;
 IF TG_OP<>'DELETE' THEN SELECT status INTO st FROM dds.load_run WHERE run_id=NEW.run_id FOR UPDATE; IF st IS DISTINCT FROM 'building' THEN RAISE EXCEPTION 'Snapshot must be building'; END IF; RETURN NEW; END IF;
 RETURN OLD;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['fact_budget_expense','fact_regional_indicator','region_period_scope'] LOOP
 EXECUTE format('DROP TRIGGER IF EXISTS guard_child ON dds.%I',t);
 EXECUTE format('CREATE TRIGGER guard_child BEFORE INSERT OR UPDATE OR DELETE ON dds.%I FOR EACH ROW EXECUTE FUNCTION dds.guard_snapshot_child()',t);
 END LOOP;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['load_run','fact_budget_expense','fact_regional_indicator','region_period_scope','clustering_model','model_feature','cluster','region_cluster','model_feature_value','cluster_centroid'] LOOP
 EXECUTE format('DROP TRIGGER IF EXISTS no_truncate ON dds.%I',t);
 EXECUTE format('CREATE TRIGGER no_truncate BEFORE TRUNCATE ON dds.%I FOR EACH STATEMENT EXECUTE FUNCTION dds.reject_catalog_change()',t);
 END LOOP;
END $$;
COMMIT;
