BEGIN;
CREATE SCHEMA IF NOT EXISTS dmt;
CREATE TABLE IF NOT EXISTS dmt.dim_metric(
 metric_id smallint PRIMARY KEY,metric_code text NOT NULL,metric_version text NOT NULL,
 metric_name text NOT NULL,unit_id smallint NOT NULL REFERENCES dds.dim_unit,
 definition text NOT NULL,requires_population boolean NOT NULL,requires_deflator boolean NOT NULL,
 UNIQUE(metric_code,metric_version));
INSERT INTO dmt.dim_metric VALUES
 (1,'nominal','v1','Номинальные расходы',1,'executed_rub',false,false),
 (2,'share','v1','Доля расходов',4,'100 * executed / TOTAL',false,false),
 (3,'per_capita','v1','Расходы на душу',7,'executed / annual mean population',true,false),
 (4,'real','v1','Расходы в ценах 2021',1,'Annual mean CPI chain required; not approved',false,true),
 (5,'plan_execution','v1','Исполнение плана',5,'100 * executed / approved',false,false)
 ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS dmt.analysis_run(
 analysis_run_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 model_id bigint NOT NULL REFERENCES dds.clustering_model,method_version text NOT NULL,code_commit text NOT NULL,
 params jsonb NOT NULL,params_sha256 text NOT NULL CHECK(params_sha256 ~ '^[0-9a-f]{64}$'),
 started_at timestamptz NOT NULL DEFAULT clock_timestamp(),finished_at timestamptz,
 status text NOT NULL CHECK(status IN ('building','success','failed')),failure_reason text,
 CHECK((status='building')=(finished_at IS NULL)),CHECK((status='failed')=(failure_reason IS NOT NULL)));
CREATE UNIQUE INDEX IF NOT EXISTS analysis_success_uq ON dmt.analysis_run(model_id,method_version,code_commit,params_sha256) WHERE status='success';
CREATE TABLE IF NOT EXISTS dmt.metric_observation(
 observation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 analysis_run_id bigint NOT NULL REFERENCES dmt.analysis_run,region_id text NOT NULL REFERENCES dds.dim_region,
 year smallint NOT NULL REFERENCES dds.dim_period,budget_type_id smallint NOT NULL REFERENCES dds.dim_budget_type,
 section_code text NOT NULL REFERENCES dds.dim_budget_section CHECK(section_code<>'TOTAL'),
 metric_id smallint NOT NULL REFERENCES dmt.dim_metric,metric_value numeric,
 metric_status text NOT NULL CHECK(metric_status IN ('computed','missing_input','zero_denominator','scope_blocked','method_unapproved')),reason text,
 CHECK((metric_status='computed')=(metric_value IS NOT NULL)),CHECK(metric_status='computed' OR reason IS NOT NULL),
 UNIQUE(analysis_run_id,region_id,year,budget_type_id,section_code,metric_id));
CREATE TABLE IF NOT EXISTS dmt.signal_result(
 observation_id bigint REFERENCES dmt.metric_observation,signal_type text CHECK(signal_type IN ('structural','temporal')),
 baseline_value numeric,baseline_count integer NOT NULL CHECK(baseline_count>=0),
 absolute_delta numeric,relative_delta_pct numeric,money_impact_rub numeric,robust_score numeric,
 decision text NOT NULL CHECK(decision IN ('signal','no_signal','not_evaluable','diagnostic')),reason text,
 PRIMARY KEY(observation_id,signal_type),CHECK(decision IN ('signal','no_signal') OR reason IS NOT NULL),
 CHECK(baseline_value IS NOT NULL OR (absolute_delta IS NULL AND relative_delta_pct IS NULL AND money_impact_rub IS NULL AND robust_score IS NULL)));
CREATE TABLE IF NOT EXISTS dmt.signal_reference_member(
 observation_id bigint,signal_type text,reference_observation_id bigint REFERENCES dmt.metric_observation,
 peer_rank smallint,peer_distance numeric,reference_distance numeric,
 PRIMARY KEY(observation_id,signal_type,reference_observation_id),
 FOREIGN KEY(observation_id,signal_type) REFERENCES dmt.signal_result,
 CHECK(observation_id<>reference_observation_id),
 CHECK((signal_type='structural' AND peer_rank>0 AND peer_distance>=0 AND reference_distance>=0 AND peer_rank IS NOT NULL AND peer_distance IS NOT NULL AND reference_distance IS NOT NULL) OR
 (signal_type='temporal' AND peer_rank IS NULL AND peer_distance IS NULL AND reference_distance IS NULL)));
CREATE UNIQUE INDEX IF NOT EXISTS reference_rank_uq ON dmt.signal_reference_member(observation_id,signal_type,peer_rank) WHERE peer_rank IS NOT NULL;
CREATE INDEX IF NOT EXISTS reference_reverse_idx ON dmt.signal_reference_member(reference_observation_id);
CREATE INDEX IF NOT EXISTS signal_decision_idx ON dmt.signal_result(signal_type,decision);
COMMIT;
