-- Quality checks are scoped to one immutable input batch. Unknowns remain NULL.
CREATE OR REPLACE VIEW stage.treasury_quality AS
WITH region_year AS (
    SELECT batch_id, year, treasury_code, count(*) AS n,
           count(*) FILTER (WHERE section_code = 'TOTAL') AS totals,
           sum(executed_rub) FILTER (WHERE section_code <> 'TOTAL') AS section_execution,
           max(executed_rub) FILTER (WHERE section_code = 'TOTAL') AS total_execution,
           sum(approved_rub) FILTER (WHERE section_code <> 'TOTAL') AS section_plan,
           max(approved_rub) FILTER (WHERE section_code = 'TOTAL') AS total_plan
    FROM stage.treasury_raw GROUP BY batch_id, year, treasury_code
), grouped AS (
    SELECT batch_id, count(*) AS region_years, count(DISTINCT treasury_code) AS regions,
           count(DISTINCT year) AS years, sum(n)::bigint AS row_count,
           count(*) FILTER (WHERE n <> 15 OR totals <> 1
              OR section_execution IS DISTINCT FROM total_execution
              OR section_plan IS DISTINCT FROM total_plan) AS failed_region_years,
           max(abs(section_execution-total_execution)) AS max_execution_diff_rub,
           max(abs(section_plan-total_plan)) AS max_plan_diff_rub
    FROM region_year GROUP BY batch_id
), missing AS (
    SELECT batch_id, count(*) FILTER (WHERE execution_status='blank') AS execution_blank,
           count(*) FILTER (WHERE execution_status='absent_row') AS absent_rows,
           count(*) FILTER (WHERE plan_status='blank') AS plan_blank
    FROM stage.treasury_raw GROUP BY batch_id
)
SELECT g.*, m.execution_blank, m.absent_rows, m.plan_blank,
       (row_count=5100 AND region_years=340 AND regions=85 AND years=4
        AND failed_region_years=0) AS passed
FROM grouped g JOIN missing m USING (batch_id);

CREATE OR REPLACE VIEW stage.rosstat_quality AS
SELECT batch_id, count(*) AS row_count, count(DISTINCT region) AS regions,
       count(DISTINCT year) AS years,
       count(*) FILTER (WHERE population_annual_mean_thousand IS NULL) AS missing_population_mean,
       count(*) FILTER (WHERE density_land_2021_person_km2 IS NULL) AS missing_density,
       count(*) FILTER (WHERE age_0_17_pct IS NULL) AS missing_age_0_17,
       count(*) FILTER (WHERE age_65_plus_pct IS NULL) AS missing_age_65_plus,
       count(*) FILTER (WHERE cpi_annual_average_pct IS NULL) AS missing_annual_cpi,
       (count(*)=340 AND count(DISTINCT region)=85 AND count(DISTINCT year)=4
        AND count(*) FILTER (WHERE year <= 2023 AND
             (population_year_end_thousand IS NULL OR population_annual_mean_thousand IS NULL
              OR urban_share_pct IS NULL OR below_working_age_pct IS NULL OR above_working_age_pct IS NULL))=0
        AND count(*) FILTER (WHERE year=2021 AND density_land_2021_person_km2 IS NULL)=0) AS passed
FROM stage.rosstat_raw GROUP BY batch_id;
