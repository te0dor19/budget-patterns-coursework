-- Run as database/schema owner in budget_patterns, after creating a dedicated LOGIN
-- budget_dashboard with NOINHERIT/NOSUPERUSER/NOCREATEDB/NOCREATEROLE/NOREPLICATION/NOBYPASSRLS.
-- No changes to data or existing objects; only grants to the new role.
BEGIN;
GRANT CONNECT ON DATABASE budget_patterns TO budget_dashboard;
GRANT USAGE ON SCHEMA dds, dmt TO budget_dashboard;
GRANT SELECT ON dds.load_run, dds.clustering_model, dds.dim_region,
 dds.dim_budget_section, dds.fact_budget_expense, dds.region_period_scope,
 dds.budget_lineage, dds.indicator_lineage TO budget_dashboard;
GRANT SELECT ON dmt.analysis_run, dmt.metric_observation, dmt.signal_result,
 dmt.signal_reference_member, dmt.v_expense_metrics, dmt.v_structural_signals
 TO budget_dashboard;
GRANT SELECT ON dmt.v_all_signals, dmt.v_temporal_signals, dmt.v_cluster_profile, dmt.dim_metric TO budget_dashboard;
ALTER ROLE budget_dashboard IN DATABASE budget_patterns SET default_transaction_read_only = on;
COMMIT;
