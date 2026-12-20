-- Wide input panel, not a harmonized region dimension. Land-area/density originate
-- from the already prepared combined panel (Rosreestr + Rosstat + GDP CSV).
CREATE TABLE IF NOT EXISTS stage.rosstat_raw (
    batch_id bigint NOT NULL REFERENCES stage.load_batch(batch_id),
    csv_row_number integer NOT NULL CHECK (csv_row_number >= 2),
    region text NOT NULL CHECK (btrim(region) <> ''),
    year smallint NOT NULL CHECK (year BETWEEN 2021 AND 2024),
    population_year_end_thousand numeric,
    population_annual_mean_thousand numeric,
    urban_share_pct numeric,
    below_working_age_pct numeric,
    above_working_age_pct numeric,
    cpi_dec_dec_pct numeric NOT NULL,
    fixed_basket_rub numeric NOT NULL,
    fixed_basket_relative_rf_pct numeric NOT NULL,
    grp_per_capita_rub numeric NOT NULL,
    land_area_km2_2021 numeric NOT NULL,
    density_land_2021_person_km2 numeric,
    age_0_17_pct numeric,
    age_65_plus_pct numeric,
    cpi_annual_average_pct numeric,
    PRIMARY KEY (batch_id, region, year),
    UNIQUE (batch_id, csv_row_number)
);
