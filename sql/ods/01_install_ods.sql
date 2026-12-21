-- Install ODS only. PostgreSQL 18; run as owner of budget_patterns.
BEGIN;
CREATE SCHEMA IF NOT EXISTS ods;
SELECT pg_advisory_xact_lock(182026, 1);
CREATE TABLE IF NOT EXISTS ods.region (
 region_id text PRIMARY KEY CHECK (region_id ~ '^R[0-9]{3}$'),
 region_name text NOT NULL UNIQUE,
 federal_district text NOT NULL,
 territory_scope text NOT NULL CHECK (territory_scope IN ('subject','excludes_autonomous_okrugs'))
);
CREATE TABLE IF NOT EXISTS ods.region_source_map (
 source_system text NOT NULL CHECK (source_system IN ('treasury','rosstat')),
 source_key text NOT NULL,
 region_id text NOT NULL REFERENCES ods.region,
 audit_source_label text NOT NULL,
 PRIMARY KEY (source_system,source_key),
 UNIQUE (source_system,region_id)
);
CREATE TABLE IF NOT EXISTS ods.processed_batch (
 batch_id bigint PRIMARY KEY REFERENCES stage.load_batch(batch_id),
 source_system text NOT NULL CHECK (source_system IN ('treasury','rosstat')),
 processed_at timestamptz NOT NULL,
 input_rows bigint NOT NULL CHECK (input_rows>0),
 inserted_keys bigint NOT NULL CHECK (inserted_keys>=0),
 changed_keys bigint NOT NULL CHECK (changed_keys>=0),
 unchanged_keys bigint NOT NULL CHECK (unchanged_keys>=0),
 CHECK (input_rows=inserted_keys+changed_keys+unchanged_keys)
);
CREATE TEMP TABLE ods_seed (region_id text, region_name text, federal_district text, territory_scope text, source_label text, treasury_code text, rosstat_region text) ON COMMIT DROP;
INSERT INTO ods_seed VALUES
('R001','Белгородская область','Центральный федеральный округ','subject','Белгородская область','26','Белгородская область'),
('R002','Брянская область','Центральный федеральный округ','subject','Брянская область','27','Брянская область'),
('R003','Владимирская область','Центральный федеральный округ','subject','Владимирская область','28','Владимирская область'),
('R004','Воронежская область','Центральный федеральный округ','subject','Воронежская область','31','Воронежская область'),
('R005','Ивановская область','Центральный федеральный округ','subject','Ивановская область','33','Ивановская область'),
('R006','Калужская область','Центральный федеральный округ','subject','Калужская область','37','Калужская область'),
('R007','Костромская область','Центральный федеральный округ','subject','Костромская область','41','Костромская область'),
('R008','Курская область','Центральный федеральный округ','subject','Курская область','44','Курская область'),
('R009','Липецкая область','Центральный федеральный округ','subject','Липецкая область','46','Липецкая область'),
('R010','Московская область','Центральный федеральный округ','subject','Московская область','48','Московская область'),
('R011','Орловская область','Центральный федеральный округ','subject','Орловская область','54','Орловская область'),
('R012','Рязанская область','Центральный федеральный округ','subject','Рязанская область','59','Рязанская область'),
('R013','Смоленская область','Центральный федеральный округ','subject','Смоленская область','63','Смоленская область'),
('R014','Тамбовская область','Центральный федеральный округ','subject','Тамбовская область','64','Тамбовская область'),
('R015','Тверская область','Центральный федеральный округ','subject','Тверская область','36','Тверская область'),
('R016','Тульская область','Центральный федеральный округ','subject','Тульская область','66','Тульская область'),
('R017','Ярославская область','Центральный федеральный округ','subject','Ярославская область','71','Ярославская область'),
('R018','г. Москва','Центральный федеральный округ','subject','г. Москва','73','г. Москва'),
('R019','Республика Карелия','Северо-Западный федеральный округ','subject','Республика Карелия','06','Республика Карелия'),
('R020','Республика Коми','Северо-Западный федеральный округ','subject','Республика Коми','07','Республика Коми'),
('R021','Ненецкий автономный округ','Северо-Западный федеральный округ','subject','Ненецкий автономный округ','84','Ненецкий автономный округ'),
('R022','Архангельская область','Северо-Западный федеральный округ','excludes_autonomous_okrugs','Архангельская область без автономного округа','24','Архангельская область (без АО)'),
('R023','Вологодская область','Северо-Западный федеральный округ','subject','Вологодская область','30','Вологодская область'),
('R024','Калининградская область','Северо-Западный федеральный округ','subject','Калининградская область','35','Калининградская область'),
('R025','Ленинградская область','Северо-Западный федеральный округ','subject','Ленинградская область','45','Ленинградская область'),
('R026','Мурманская область','Северо-Западный федеральный округ','subject','Мурманская область','49','Мурманская область'),
('R027','Новгородская область','Северо-Западный федеральный округ','subject','Новгородская область','50','Новгородская область'),
('R028','Псковская область','Северо-Западный федеральный округ','subject','Псковская область','57','Псковская область'),
('R029','г. Санкт-Петербург','Северо-Западный федеральный округ','subject','г. Санкт-Петербург','72','г. Санкт-Петербург'),
('R030','Республика Адыгея','Южный федеральный округ','subject','Республика Адыгея','76','Республика Адыгея (Адыгея)'),
('R031','Республика Калмыкия','Южный федеральный округ','subject','Республика Калмыкия','05','Республика Калмыкия'),
('R032','Республика Крым','Южный федеральный округ','subject','Республика Крым','75','Республика Крым'),
('R033','Краснодарский край','Южный федеральный округ','subject','Краснодарский край','18','Краснодарский край'),
('R034','Астраханская область','Южный федеральный округ','subject','Астраханская область','25','Астраханская область'),
('R035','Волгоградская область','Южный федеральный округ','subject','Волгоградская область','29','Волгоградская область'),
('R036','Ростовская область','Южный федеральный округ','subject','Ростовская область','58','Ростовская область'),
('R037','г. Севастополь','Южный федеральный округ','subject','г. Севастополь','74','г. Севастополь'),
('R038','Республика Дагестан','Северо-Кавказский федеральный округ','subject','Республика Дагестан','03','Республика Дагестан'),
('R039','Республика Ингушетия','Северо-Кавказский федеральный округ','subject','Республика Ингушетия','14','Республика Ингушетия'),
('R040','Кабардино-Балкарская Республика','Северо-Кавказский федеральный округ','subject','Кабардино-Балкарская Республика','04','Кабардино-Балкарская Республика'),
('R041','Карачаево-Черкесская Республика','Северо-Кавказский федеральный округ','subject','Карачаево-Черкесская Республика','79','Карачаево-Черкесская Республика'),
('R042','Республика Северная Осетия - Алания','Северо-Кавказский федеральный округ','subject','Республика Северная Осетия - Алания','10','Республика Северная Осетия – Алания'),
('R043','Чеченская Республика','Северо-Кавказский федеральный округ','subject','Чеченская Республика','94','Чеченская Республика'),
('R044','Ставропольский край','Северо-Кавказский федеральный округ','subject','Ставропольский край','21','Ставропольский край'),
('R045','Республика Башкортостан','Приволжский федеральный округ','subject','Республика Башкортостан','01','Республика Башкортостан'),
('R046','Республика Марий Эл','Приволжский федеральный округ','subject','Республика Марий Эл','08','Республика Марий Эл'),
('R047','Республика Мордовия','Приволжский федеральный округ','subject','Республика Мордовия','09','Республика Мордовия'),
('R048','Республика Татарстан','Приволжский федеральный округ','subject','Республика Татарстан','11','Республика Татарстан (Татарстан)'),
('R049','Удмуртская Республика','Приволжский федеральный округ','subject','Удмуртская Республика','13','Удмуртская Республика'),
('R050','Чувашская Республика','Приволжский федеральный округ','subject','Чувашская Республика','15','Чувашская Республика – Чувашия'),
('R051','Пермский край','Приволжский федеральный округ','subject','Пермский край','56','Пермский край'),
('R052','Кировская область','Приволжский федеральный округ','subject','Кировская область','40','Кировская область'),
('R053','Нижегородская область','Приволжский федеральный округ','subject','Нижегородская область','32','Нижегородская область'),
('R054','Оренбургская область','Приволжский федеральный округ','subject','Оренбургская область','53','Оренбургская область'),
('R055','Пензенская область','Приволжский федеральный округ','subject','Пензенская область','55','Пензенская область'),
('R056','Самарская область','Приволжский федеральный округ','subject','Самарская область','42','Самарская область'),
('R057','Саратовская область','Приволжский федеральный округ','subject','Саратовская область','60','Саратовская область'),
('R058','Ульяновская область','Приволжский федеральный округ','subject','Ульяновская область','68','Ульяновская область'),
('R059','Курганская область','Уральский федеральный округ','subject','Курганская область','43','Курганская область'),
('R060','Свердловская область','Уральский федеральный округ','subject','Свердловская область','62','Свердловская область'),
('R061','Ханты-Мансийский автономный округ – Югра','Уральский федеральный округ','subject','Ханты-Мансийский автономный округ – Югра','87','Ханты-Мансийский автономный округ – Югра'),
('R062','Ямало-Ненецкий автономный округ','Уральский федеральный округ','subject','Ямало-Ненецкий автономный округ','90','Ямало-Ненецкий автономный округ'),
('R063','Тюменская область','Уральский федеральный округ','excludes_autonomous_okrugs','Тюменская область без автономных округов','67','Тюменская область (без АО)'),
('R064','Челябинская область','Уральский федеральный округ','subject','Челябинская область','69','Челябинская область'),
('R065','Республика Алтай','Сибирский федеральный округ','subject','Республика Алтай','77','Республика Алтай'),
('R066','Республика Тыва','Сибирский федеральный округ','subject','Республика Тыва','12','Республика Тыва'),
('R067','Республика Хакасия','Сибирский федеральный округ','subject','Республика Хакасия','80','Республика Хакасия'),
('R068','Алтайский край','Сибирский федеральный округ','subject','Алтайский край','17','Алтайский край'),
('R069','Красноярский край','Сибирский федеральный округ','subject','Красноярский край','19','Красноярский край'),
('R070','Иркутская область','Сибирский федеральный округ','subject','Иркутская область','34','Иркутская область'),
('R071','Кемеровская область','Сибирский федеральный округ','subject','Кемеровская область','39','Кемеровская область – Кузбасс'),
('R072','Новосибирская область','Сибирский федеральный округ','subject','Новосибирская область','51','Новосибирская область'),
('R073','Омская область','Сибирский федеральный округ','subject','Омская область','52','Омская область'),
('R074','Томская область','Сибирский федеральный округ','subject','Томская область','65','Томская область'),
('R075','Республика Бурятия','Дальневосточный федеральный округ','subject','Республика Бурятия','02','Республика Бурятия'),
('R076','Республика Саха (Якутия)','Дальневосточный федеральный округ','subject','Республика Саха (Якутия)','16','Республика Саха (Якутия)'),
('R077','Забайкальский край','Дальневосточный федеральный округ','subject','Забайкальский край','91','Забайкальский край'),
('R078','Камчатский край','Дальневосточный федеральный округ','subject','Камчатский край','38','Камчатский край'),
('R079','Приморский край','Дальневосточный федеральный округ','subject','Приморский край','20','Приморский край'),
('R080','Хабаровский край','Дальневосточный федеральный округ','subject','Хабаровский край','22','Хабаровский край'),
('R081','Амурская область','Дальневосточный федеральный округ','subject','Амурская область','23','Амурская область'),
('R082','Магаданская область','Дальневосточный федеральный округ','subject','Магаданская область','47','Магаданская область'),
('R083','Сахалинская область','Дальневосточный федеральный округ','subject','Сахалинская область','61','Сахалинская область'),
('R084','Еврейская автономная область','Дальневосточный федеральный округ','subject','Еврейская автономная область','78','Еврейская автономная область'),
('R085','Чукотский автономный округ','Дальневосточный федеральный округ','subject','Чукотский автономный округ','88','Чукотский автономный округ');

INSERT INTO ods.region SELECT region_id,region_name,federal_district,territory_scope FROM ods_seed WHERE true ON CONFLICT DO NOTHING;
INSERT INTO ods.region_source_map SELECT source_system,source_key,region_id,audit_source_label FROM (SELECT 'treasury' AS source_system,treasury_code AS source_key,region_id,treasury_code AS audit_source_label FROM ods_seed UNION ALL SELECT 'rosstat',rosstat_region,region_id,source_label FROM ods_seed) seed_map WHERE true ON CONFLICT DO NOTHING;
DO $$
BEGIN
 IF (SELECT count(*) FROM ods.region)<>85 OR (SELECT count(*) FROM ods.region_source_map)<>170
 OR EXISTS (SELECT region_id,region_name,federal_district,territory_scope FROM ods_seed EXCEPT SELECT * FROM ods.region)
 OR EXISTS (SELECT 'treasury',treasury_code,region_id,treasury_code FROM ods_seed UNION ALL SELECT 'rosstat',rosstat_region,region_id,source_label FROM ods_seed EXCEPT SELECT * FROM ods.region_source_map)
 THEN RAISE EXCEPTION 'ODS mapping differs from approved 85-region seed'; END IF;
END $$;

CREATE TABLE IF NOT EXISTS ods.budget_expense_hist (
 version_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 region_id text NOT NULL REFERENCES ods.region, year smallint NOT NULL CHECK (year BETWEEN 2021 AND 2024), section_code text NOT NULL CHECK (section_code IN ('0100','0200','0300','0400','0500','0600','0700','0800','0900','1000','1100','1200','1300','1400','TOTAL')), section_label text, executed_rub numeric(20,2), approved_rub numeric(20,2), execution_status text NOT NULL CHECK (execution_status IN ('reported','blank','absent_row')), plan_status text NOT NULL CHECK (plan_status IN ('reported','blank','absent_row')), source_report_date date NOT NULL CHECK (source_report_date=make_date(year+1,1,1)),
 valid_from timestamptz NOT NULL,
 valid_to timestamptz,
 is_current boolean GENERATED ALWAYS AS (valid_to IS NULL) STORED,
 origin_batch_id bigint NOT NULL,
 origin_csv_row_number integer NOT NULL,
 FOREIGN KEY (origin_batch_id,origin_csv_row_number) REFERENCES stage.treasury_raw(batch_id,csv_row_number),
 UNIQUE (region_id, year, section_code,valid_from),
 CHECK (valid_to IS NULL OR valid_to>valid_from),
 CHECK ((executed_rub IS NOT NULL)=(execution_status='reported')),
 CHECK ((approved_rub IS NOT NULL)=(plan_status='reported'))
);
CREATE UNIQUE INDEX IF NOT EXISTS budget_expense_hist_current_uq ON ods.budget_expense_hist (region_id, year, section_code) WHERE valid_to IS NULL;
CREATE TABLE IF NOT EXISTS ods.treasury_lineage (
 batch_id bigint NOT NULL,
 csv_row_number integer NOT NULL,
 version_id bigint NOT NULL REFERENCES ods.budget_expense_hist,
 PRIMARY KEY(batch_id,csv_row_number),
 FOREIGN KEY (batch_id,csv_row_number) REFERENCES stage.treasury_raw(batch_id,csv_row_number),
 FOREIGN KEY (batch_id) REFERENCES ods.processed_batch(batch_id)
);
CREATE INDEX IF NOT EXISTS treasury_lineage_version_idx ON ods.treasury_lineage(version_id);
CREATE OR REPLACE VIEW ods.treasury_input AS
 SELECT r.batch_id,r.csv_row_number,m.region_id,r.year,r.section_code,r.section_label,r.executed_rub,r.approved_rub,r.execution_status,r.plan_status,r.source_report_date
 FROM stage.treasury_raw r JOIN ods.region_source_map m ON m.source_system='treasury' AND m.source_key=r.treasury_code;
CREATE OR REPLACE VIEW ods.treasury_current AS SELECT * FROM ods.budget_expense_hist WHERE valid_to IS NULL;

CREATE TABLE IF NOT EXISTS ods.regional_indicator_hist (
 version_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 region_id text NOT NULL REFERENCES ods.region, year smallint NOT NULL CHECK (year BETWEEN 2021 AND 2024), population_year_end_thousand numeric, population_annual_mean_thousand numeric, urban_share_pct numeric, below_working_age_pct numeric, above_working_age_pct numeric, cpi_dec_dec_pct numeric NOT NULL, fixed_basket_rub numeric NOT NULL, fixed_basket_relative_rf_pct numeric NOT NULL, grp_per_capita_rub numeric NOT NULL, land_area_km2_2021 numeric NOT NULL, density_land_2021_person_km2 numeric, age_0_17_pct numeric, age_65_plus_pct numeric, cpi_annual_average_pct numeric,
 valid_from timestamptz NOT NULL,
 valid_to timestamptz,
 is_current boolean GENERATED ALWAYS AS (valid_to IS NULL) STORED,
 origin_batch_id bigint NOT NULL,
 origin_csv_row_number integer NOT NULL,
 FOREIGN KEY (origin_batch_id,origin_csv_row_number) REFERENCES stage.rosstat_raw(batch_id,csv_row_number),
 UNIQUE (region_id, year,valid_from),
 CHECK (valid_to IS NULL OR valid_to>valid_from)
);
CREATE UNIQUE INDEX IF NOT EXISTS regional_indicator_hist_current_uq ON ods.regional_indicator_hist (region_id, year) WHERE valid_to IS NULL;
CREATE TABLE IF NOT EXISTS ods.rosstat_lineage (
 batch_id bigint NOT NULL,
 csv_row_number integer NOT NULL,
 version_id bigint NOT NULL REFERENCES ods.regional_indicator_hist,
 PRIMARY KEY(batch_id,csv_row_number),
 FOREIGN KEY (batch_id,csv_row_number) REFERENCES stage.rosstat_raw(batch_id,csv_row_number),
 FOREIGN KEY (batch_id) REFERENCES ods.processed_batch(batch_id)
);
CREATE INDEX IF NOT EXISTS rosstat_lineage_version_idx ON ods.rosstat_lineage(version_id);
CREATE OR REPLACE VIEW ods.rosstat_input AS
 SELECT r.batch_id,r.csv_row_number,m.region_id,r.year,r.population_year_end_thousand,r.population_annual_mean_thousand,r.urban_share_pct,r.below_working_age_pct,r.above_working_age_pct,r.cpi_dec_dec_pct,r.fixed_basket_rub,r.fixed_basket_relative_rf_pct,r.grp_per_capita_rub,r.land_area_km2_2021,r.density_land_2021_person_km2,r.age_0_17_pct,r.age_65_plus_pct,r.cpi_annual_average_pct
 FROM stage.rosstat_raw r JOIN ods.region_source_map m ON m.source_system='rosstat' AND m.source_key=r.region;
CREATE OR REPLACE VIEW ods.rosstat_current AS SELECT * FROM ods.regional_indicator_hist WHERE valid_to IS NULL;

-- One transaction per invocation; optional source filter for separate BPMN tasks.
CREATE OR REPLACE FUNCTION ods.apply_pending(p_source text DEFAULT NULL)
RETURNS TABLE(applied_batch_id bigint, system_name text, new_keys bigint, revised_keys bigint, same_keys bigint)
LANGUAGE plpgsql AS $$
DECLARE b record; ts timestamptz; n bigint; changed bigint; inserted bigint; linked bigint;
BEGIN
 IF p_source IS NOT NULL AND p_source NOT IN ('treasury','rosstat') THEN RAISE EXCEPTION 'Unknown source %',p_source; END IF;
 PERFORM pg_advisory_xact_lock(182026,1);
 FOR b IN SELECT l.* FROM stage.load_batch l WHERE l.status='success' AND (p_source IS NULL OR l.source_system=p_source)
 AND NOT EXISTS (SELECT 1 FROM ods.processed_batch p WHERE p.batch_id=l.batch_id)
 ORDER BY l.batch_id LOOP
  IF EXISTS (SELECT 1 FROM ods.processed_batch p WHERE p.source_system=b.source_system AND p.batch_id>b.batch_id)
  THEN RAISE EXCEPTION 'Out-of-order successful batch % for %; manual review required',b.batch_id,b.source_system; END IF;
  SELECT greatest(clock_timestamp(),coalesce(max(processed_at)+interval '1 microsecond','-infinity'::timestamptz))
  INTO ts FROM ods.processed_batch;
  changed:=0; inserted:=0; linked:=0;

  IF b.source_system='treasury' THEN
   IF b.rows_loaded IS DISTINCT FROM 5100::bigint OR NOT EXISTS
     (SELECT 1 FROM stage.treasury_quality q WHERE q.batch_id=b.batch_id AND q.passed IS TRUE)
   THEN RAISE EXCEPTION 'STAGE quality gate failed, batch %',b.batch_id; END IF;
   SELECT count(*) INTO n FROM ods.treasury_input i WHERE i.batch_id=b.batch_id;
   IF n<>5100 OR (SELECT count(*) FROM stage.treasury_raw r WHERE r.batch_id=b.batch_id)<>n
    OR (SELECT count(DISTINCT (i.region_id,i.year)) FROM ods.treasury_input i WHERE i.batch_id=b.batch_id)<>340
   THEN RAISE EXCEPTION 'Incomplete/unmapped treasury snapshot %',b.batch_id; END IF;
   UPDATE ods.budget_expense_hist h SET valid_to=ts FROM ods.treasury_input i
   WHERE i.batch_id=b.batch_id AND h.valid_to IS NULL AND h.region_id=i.region_id AND h.year=i.year AND h.section_code=i.section_code AND ROW(h.section_label,h.executed_rub,h.approved_rub,h.execution_status,h.plan_status,h.source_report_date) IS DISTINCT FROM ROW(i.section_label,i.executed_rub,i.approved_rub,i.execution_status,i.plan_status,i.source_report_date);
   GET DIAGNOSTICS changed=ROW_COUNT;
   INSERT INTO ods.budget_expense_hist (region_id,year,section_code,section_label,executed_rub,approved_rub,execution_status,plan_status,source_report_date,valid_from,origin_batch_id,origin_csv_row_number)
   SELECT i.region_id,i.year,i.section_code,i.section_label,i.executed_rub,i.approved_rub,i.execution_status,i.plan_status,i.source_report_date,ts,i.batch_id,i.csv_row_number
   FROM ods.treasury_input i WHERE i.batch_id=b.batch_id
   AND NOT EXISTS (SELECT 1 FROM ods.budget_expense_hist h WHERE h.valid_to IS NULL AND h.region_id=i.region_id AND h.year=i.year AND h.section_code=i.section_code);
   GET DIAGNOSTICS inserted=ROW_COUNT;
   INSERT INTO ods.processed_batch VALUES(b.batch_id,b.source_system,ts,n,inserted-changed,changed,n-inserted);
   INSERT INTO ods.treasury_lineage(batch_id,csv_row_number,version_id)
   SELECT i.batch_id,i.csv_row_number,h.version_id FROM ods.treasury_input i
   JOIN ods.budget_expense_hist h ON h.region_id=i.region_id AND h.year=i.year AND h.section_code=i.section_code AND h.valid_to IS NULL
   WHERE i.batch_id=b.batch_id;
   GET DIAGNOSTICS linked=ROW_COUNT;

  ELSIF b.source_system='rosstat' THEN
   IF b.rows_loaded IS DISTINCT FROM 340::bigint OR NOT EXISTS
     (SELECT 1 FROM stage.rosstat_quality q WHERE q.batch_id=b.batch_id AND q.passed IS TRUE)
   THEN RAISE EXCEPTION 'STAGE quality gate failed, batch %',b.batch_id; END IF;
   SELECT count(*) INTO n FROM ods.rosstat_input i WHERE i.batch_id=b.batch_id;
   IF n<>340 OR (SELECT count(*) FROM stage.rosstat_raw r WHERE r.batch_id=b.batch_id)<>n
    OR (SELECT count(DISTINCT (i.region_id,i.year)) FROM ods.rosstat_input i WHERE i.batch_id=b.batch_id)<>340
   THEN RAISE EXCEPTION 'Incomplete/unmapped rosstat snapshot %',b.batch_id; END IF;
   UPDATE ods.regional_indicator_hist h SET valid_to=ts FROM ods.rosstat_input i
   WHERE i.batch_id=b.batch_id AND h.valid_to IS NULL AND h.region_id=i.region_id AND h.year=i.year AND ROW(h.population_year_end_thousand,h.population_annual_mean_thousand,h.urban_share_pct,h.below_working_age_pct,h.above_working_age_pct,h.cpi_dec_dec_pct,h.fixed_basket_rub,h.fixed_basket_relative_rf_pct,h.grp_per_capita_rub,h.land_area_km2_2021,h.density_land_2021_person_km2,h.age_0_17_pct,h.age_65_plus_pct,h.cpi_annual_average_pct) IS DISTINCT FROM ROW(i.population_year_end_thousand,i.population_annual_mean_thousand,i.urban_share_pct,i.below_working_age_pct,i.above_working_age_pct,i.cpi_dec_dec_pct,i.fixed_basket_rub,i.fixed_basket_relative_rf_pct,i.grp_per_capita_rub,i.land_area_km2_2021,i.density_land_2021_person_km2,i.age_0_17_pct,i.age_65_plus_pct,i.cpi_annual_average_pct);
   GET DIAGNOSTICS changed=ROW_COUNT;
   INSERT INTO ods.regional_indicator_hist (region_id,year,population_year_end_thousand,population_annual_mean_thousand,urban_share_pct,below_working_age_pct,above_working_age_pct,cpi_dec_dec_pct,fixed_basket_rub,fixed_basket_relative_rf_pct,grp_per_capita_rub,land_area_km2_2021,density_land_2021_person_km2,age_0_17_pct,age_65_plus_pct,cpi_annual_average_pct,valid_from,origin_batch_id,origin_csv_row_number)
   SELECT i.region_id,i.year,i.population_year_end_thousand,i.population_annual_mean_thousand,i.urban_share_pct,i.below_working_age_pct,i.above_working_age_pct,i.cpi_dec_dec_pct,i.fixed_basket_rub,i.fixed_basket_relative_rf_pct,i.grp_per_capita_rub,i.land_area_km2_2021,i.density_land_2021_person_km2,i.age_0_17_pct,i.age_65_plus_pct,i.cpi_annual_average_pct,ts,i.batch_id,i.csv_row_number
   FROM ods.rosstat_input i WHERE i.batch_id=b.batch_id
   AND NOT EXISTS (SELECT 1 FROM ods.regional_indicator_hist h WHERE h.valid_to IS NULL AND h.region_id=i.region_id AND h.year=i.year);
   GET DIAGNOSTICS inserted=ROW_COUNT;
   INSERT INTO ods.processed_batch VALUES(b.batch_id,b.source_system,ts,n,inserted-changed,changed,n-inserted);
   INSERT INTO ods.rosstat_lineage(batch_id,csv_row_number,version_id)
   SELECT i.batch_id,i.csv_row_number,h.version_id FROM ods.rosstat_input i
   JOIN ods.regional_indicator_hist h ON h.region_id=i.region_id AND h.year=i.year AND h.valid_to IS NULL
   WHERE i.batch_id=b.batch_id;
   GET DIAGNOSTICS linked=ROW_COUNT;

  ELSE RAISE EXCEPTION 'Unsupported source %',b.source_system;
  END IF;
  IF linked<>n THEN RAISE EXCEPTION 'Lineage count mismatch for batch %',b.batch_id; END IF;
  RETURN QUERY SELECT b.batch_id,b.source_system,inserted-changed,changed,n-inserted;
 END LOOP;
END $$;
COMMIT;
