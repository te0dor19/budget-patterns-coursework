"""Allowlisted read queries; all parameters are bound by psycopg."""
RUNS = """
SELECT a.analysis_run_id, a.model_id, c.run_id, c.model_code,
       a.method_version, a.code_commit, a.params, a.params_sha256,
       c.code_commit AS model_commit, c.environment_sha256,
       c.feature_spec_version, c.base_year, c.algorithm, c.algorithm_params
FROM dmt.analysis_run a
JOIN dds.clustering_model c USING (model_id)
JOIN dds.load_run l USING (run_id)
WHERE a.analysis_run_id IN (%s, %s) AND a.status='success'
  AND c.model_status='fitted' AND l.status='success'
ORDER BY a.analysis_run_id
"""
REGIONS = """
SELECT region_id, region_name, territory_scope FROM dds.dim_region
ORDER BY region_name, region_id
"""
TOTALS = """
SELECT f.year, f.region_id, r.region_name, f.executed_rub, f.execution_status
FROM dds.fact_budget_expense f JOIN dds.dim_region r USING(region_id)
WHERE f.run_id=%s AND f.budget_type_id=1 AND f.section_code='TOTAL'
ORDER BY f.year, f.region_id
"""
SECTIONS = """
SELECT f.year, f.region_id, r.region_name, f.section_code, b.section_name,
       f.executed_rub, f.execution_status
FROM dds.fact_budget_expense f JOIN dds.dim_budget_section b USING(section_code)
JOIN dds.dim_region r USING(region_id)
WHERE f.run_id=%s AND f.budget_type_id=1 AND NOT b.is_total
  AND f.year=%s AND f.region_id=%s
ORDER BY b.sort_order
"""
SIGNALS = """
SELECT observation_id, analysis_run_id, model_id, run_id, region_id, region_name,
       year, budget_type_id, section_code, section_name, metric_id, metric_code,
       metric_value, metric_status, reason, baseline_value, baseline_count,
       absolute_delta, relative_delta_pct, money_impact_rub, robust_score,
       decision, signal_reason, allow_structural, allow_cross_source, allow_temporal,
       expense_ods_version_id, total_ods_version_id, population_ods_version_id
FROM dmt.v_structural_signals
WHERE analysis_run_id=%s AND budget_type_id=1 AND year=%s AND region_id=%s
  AND metric_code=%s
ORDER BY section_code
"""
PEERS = """
SELECT p.reference_observation_id, p.peer_rank, p.peer_distance, p.reference_distance,
       b.region_id, b.region_name, b.year, b.section_code, b.metric_code,
       b.metric_value, b.metric_status, b.analysis_run_id, b.run_id,
       b.expense_ods_version_id, b.total_ods_version_id, b.population_ods_version_id
FROM dmt.signal_reference_member p
JOIN dmt.metric_observation o ON o.observation_id=p.observation_id
JOIN dmt.v_expense_metrics b ON b.observation_id=p.reference_observation_id
WHERE p.observation_id=%s AND p.signal_type='structural'
  AND o.analysis_run_id=%s AND b.analysis_run_id=o.analysis_run_id
  AND (b.year,b.budget_type_id,b.section_code,b.metric_id) =
      (o.year,o.budget_type_id,o.section_code,o.metric_id)
ORDER BY p.peer_rank
"""
BUDGET_LINEAGE = """
SELECT run_id, region_id, year, budget_type_id, section_code, executed_rub,
       approved_rub, execution_status, plan_status, ods_version_id,
       observed_batch_id, observed_csv_row_number, origin_batch_id,
       origin_csv_row_number, file_sha256
FROM dds.budget_lineage
WHERE run_id=%s AND region_id=%s AND year=%s AND budget_type_id=1
  AND section_code=%s AND ods_version_id=%s
"""
POPULATION_LINEAGE = """
SELECT run_id, region_id, year, indicator_id, value, value_status, source_field,
       conversion_factor, ods_version_id, observed_batch_id, observed_csv_row_number,
       origin_batch_id, origin_csv_row_number, file_sha256
FROM dds.indicator_lineage
WHERE run_id=%s AND region_id=%s AND year=%s AND indicator_id=2 AND ods_version_id=%s
"""
SCOPE = """
SELECT budget_scope, population_scope, cross_source_status, structural_status,
       temporal_prev_status, evidence_ref, reason
FROM dds.region_period_scope WHERE run_id=%s AND region_id=%s AND year=%s
"""
COUNTS = """
SELECT a.analysis_run_id, count(*) AS observations,
       count(*) FILTER (WHERE s.decision='signal') AS signals
FROM dmt.metric_observation a
JOIN dmt.signal_result s USING(observation_id)
WHERE a.analysis_run_id=%s AND s.signal_type='structural'
GROUP BY a.analysis_run_id
"""
ALLOWLIST = (RUNS, REGIONS, TOTALS, SECTIONS, SIGNALS, PEERS, BUDGET_LINEAGE,
             POPULATION_LINEAGE, SCOPE, COUNTS)

TEMPORAL = """
SELECT year, metric_value, baseline_value, relative_delta_pct, decision, metric_status, signal_reason
FROM dmt.v_temporal_signals
WHERE analysis_run_id=%s AND region_id=%s AND section_code=%s AND metric_code=%s AND budget_type_id=1
ORDER BY year
"""
PROFILES = """
SELECT cluster_no, cluster_name, feature_no, indicator_id, observed_count, eligible_count, mean_standardized
FROM dmt.v_cluster_profile WHERE model_id=%s ORDER BY cluster_no, feature_no
"""
SENSITIVITY = """
SELECT a.analysis_run_id,c.model_code,a.params->>'k' AS k,
 a.params->>'radius_quantile' AS q,a.params->>'threshold_pct' AS threshold,
 count(*) FILTER (WHERE s.decision='signal' AND s.relative_delta_pct>0) AS above,
 count(*) FILTER (WHERE s.decision='signal' AND s.relative_delta_pct<0) AS below,
 count(*) FILTER (WHERE s.decision IN ('signal','no_signal')) AS evaluable
FROM dmt.analysis_run a JOIN dds.clustering_model c USING(model_id)
JOIN dmt.analysis_run anchor ON anchor.analysis_run_id=%s
JOIN dmt.metric_observation o ON o.analysis_run_id=a.analysis_run_id
JOIN dmt.dim_metric m USING(metric_id)
JOIN dmt.signal_result s USING(observation_id)
WHERE a.status='success' AND a.code_commit=anchor.code_commit
 AND a.method_version=anchor.method_version
 AND a.params->>'reference_model_id'=anchor.params->>'reference_model_id'
 AND m.metric_code=%s AND m.metric_version='v1' AND s.signal_type=%s AND o.budget_type_id=1
GROUP BY 1,2,3,4,5 ORDER BY 1
"""
ALLOWLIST += (TEMPORAL, PROFILES, SENSITIVITY)

COMPARE = """
SELECT o.region_id,o.year,o.section_code,m.metric_code,
 max(s.decision) FILTER (WHERE p.model_code='NC') AS nc_decision,
 max(s.decision) FILTER (WHERE p.model_code='NCF') AS ncf_decision,
 max(s.relative_delta_pct) FILTER (WHERE p.model_code='NC') AS nc_delta,
 max(s.relative_delta_pct) FILTER (WHERE p.model_code='NCF') AS ncf_delta
FROM (VALUES (%s::bigint,'NC'),(%s::bigint,'NCF')) p(analysis_run_id,model_code)
JOIN dmt.metric_observation o USING(analysis_run_id)
JOIN dmt.dim_metric m USING(metric_id)
JOIN dmt.signal_result s USING(observation_id)
WHERE m.metric_code=%s AND m.metric_version='v1'
 AND s.signal_type=%s AND o.budget_type_id=1
GROUP BY o.region_id,o.year,o.section_code,m.metric_code
HAVING count(*)=2
 AND count(*) FILTER (WHERE p.model_code='NC')=1
 AND count(*) FILTER (WHERE p.model_code='NCF')=1
"""
HEATMAP = """
SELECT region_id,region_name,section_code,section_name,relative_delta_pct,decision
FROM dmt.v_structural_signals
WHERE analysis_run_id=%s AND year=%s AND metric_code=%s AND budget_type_id=1
"""
ALLOWLIST += (COMPARE, HEATMAP)

