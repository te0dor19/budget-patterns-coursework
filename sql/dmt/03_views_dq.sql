BEGIN;
CREATE OR REPLACE VIEW dmt.v_expense_metrics AS
 SELECT o.*,a.model_id,c.run_id,c.model_code,a.params,m.metric_code,m.metric_name,m.unit_id,r.region_name,b.section_name,
 g.allow_structural,g.allow_cross_source,g.allow_temporal,f.ods_version_id AS expense_ods_version_id,t.ods_version_id AS total_ods_version_id,p.ods_version_id AS population_ods_version_id
 FROM dmt.metric_observation o JOIN dmt.analysis_run a USING(analysis_run_id) JOIN dds.clustering_model c USING(model_id)
 JOIN dmt.dim_metric m USING(metric_id) JOIN dds.dim_region r USING(region_id) JOIN dds.dim_budget_section b USING(section_code)
 JOIN dds.scope_guard g ON (g.run_id,g.region_id,g.year)=(c.run_id,o.region_id,o.year)
 JOIN dds.fact_budget_expense f ON (f.run_id,f.region_id,f.year,f.budget_type_id,f.section_code)=(c.run_id,o.region_id,o.year,o.budget_type_id,o.section_code)
 JOIN dds.fact_budget_expense t ON (t.run_id,t.region_id,t.year,t.budget_type_id)=(c.run_id,o.region_id,o.year,o.budget_type_id) AND t.section_code='TOTAL'
 LEFT JOIN dds.fact_regional_indicator p ON (p.run_id,p.region_id,p.year)=(c.run_id,o.region_id,o.year) AND p.indicator_id=2
 WHERE a.status='success';
CREATE OR REPLACE VIEW dmt.v_cluster_profile AS
 SELECT c.model_id,c.cluster_no,c.cluster_name,f.feature_no,f.indicator_id,f.transform_code,cent.centroid_value,
 count(v.region_id) AS observed_count,avg(v.transformed_value) AS mean_transformed,avg(v.standardized_value) AS mean_standardized,
 count(v.region_id) FILTER(WHERE g.allow_structural AND g.allow_cross_source) AS eligible_count
 FROM dds.cluster c JOIN dds.clustering_model m USING(model_id) JOIN dds.model_feature f USING(model_id)
 JOIN dds.cluster_centroid cent USING(model_id,cluster_no,feature_no)
 JOIN dds.region_cluster a USING(model_id,cluster_no)
 JOIN dds.model_feature_value v USING(model_id,region_id,feature_no)
 JOIN dds.scope_guard g ON (g.run_id,g.region_id,g.year)=(m.run_id,a.region_id,m.base_year)
 WHERE m.model_status='fitted' AND v.value_status='observed'
 GROUP BY c.model_id,c.cluster_no,c.cluster_name,f.feature_no,f.indicator_id,f.transform_code,cent.centroid_value;
CREATE OR REPLACE VIEW dmt.v_all_signals AS SELECT o.*,s.signal_type,s.baseline_value,s.baseline_count,s.absolute_delta,s.relative_delta_pct,s.money_impact_rub,s.robust_score,s.decision,s.reason AS signal_reason
 FROM dmt.v_expense_metrics o JOIN dmt.signal_result s USING(observation_id);
CREATE OR REPLACE VIEW dmt.v_structural_signals AS SELECT * FROM dmt.v_all_signals WHERE signal_type='structural';
CREATE OR REPLACE VIEW dmt.v_temporal_signals AS SELECT s.*,r.reference_observation_id AS previous_observation_id FROM dmt.v_all_signals s LEFT JOIN dmt.signal_reference_member r USING(observation_id,signal_type) WHERE s.signal_type='temporal';
CREATE OR REPLACE VIEW dmt.v_cluster_benchmark AS SELECT * FROM dmt.v_structural_signals;
CREATE OR REPLACE FUNCTION dmt.quality(p_id bigint) RETURNS TABLE(check_name text, result text) LANGUAGE sql STABLE
SET enable_nestloop = off
AS $$
-- Function-local planner guard: discourage large nested scans over materialized run CTEs.
-- Materialize only the selected run's expensive lineage/metric view once.
-- The reference lookup uses the PK of metric_observation, not a second unbounded view.
WITH a AS MATERIALIZED (SELECT * FROM dmt.analysis_run WHERE analysis_run_id=p_id AND status='success'),
 o AS MATERIALIZED (SELECT observation_id,analysis_run_id,region_id,year,budget_type_id,section_code,metric_id,metric_code,metric_value,metric_status,
 model_id,run_id,allow_structural,allow_cross_source,allow_temporal,expense_ods_version_id FROM dmt.v_expense_metrics WHERE analysis_run_id=p_id),
 s AS MATERIALIZED (SELECT o.*,s.signal_type,s.baseline_value,s.baseline_count,s.absolute_delta,s.relative_delta_pct,s.money_impact_rub,s.decision
 FROM o JOIN dmt.signal_result s USING(observation_id)),
 refs AS MATERIALIZED (SELECT r.*,o.region_id,o.year,o.metric_id,o.section_code,o.budget_type_id,o.allow_structural,o.allow_cross_source,o.allow_temporal,o.model_id,
 b.region_id peer,b.year peer_year,b.metric_id peer_metric,b.section_code peer_section,b.budget_type_id peer_budget,b.analysis_run_id peer_run,b.metric_value peer_value,b.metric_status peer_status,
 peer.allow_structural peer_structural,peer.allow_cross_source peer_cross,peer.observation_id peer_visible
 FROM o JOIN dmt.signal_reference_member r USING(observation_id)
 JOIN dmt.metric_observation b ON b.observation_id=r.reference_observation_id
 LEFT JOIN o peer ON peer.observation_id=b.observation_id),
 counts AS MATERIALIZED (SELECT observation_id,signal_type,count(*) n,percentile_cont(.5) WITHIN GROUP(ORDER BY peer_value)::numeric med FROM refs GROUP BY 1,2),
 lineage AS MATERIALIZED (SELECT DISTINCT l.run_id,l.ods_version_id FROM dds.budget_lineage l JOIN (SELECT DISTINCT run_id FROM o) r USING(run_id)),
 checks(name,ok) AS (
 SELECT 'success_run',count(*)=1 FROM a
 UNION ALL SELECT 'metrics_23800',count(*)=23800 FROM o
 UNION ALL SELECT 'regions_85',count(DISTINCT region_id)=85 FROM o
 UNION ALL SELECT 'years_4',count(DISTINCT year)=4 FROM o
 UNION ALL SELECT 'sections_14',count(DISTINCT section_code)=14 AND count(*) FILTER(WHERE section_code='TOTAL')=0 FROM o
 UNION ALL SELECT 'metrics_5',count(DISTINCT metric_id)=5 FROM o
 UNION ALL SELECT 'signals_47600',count(*)=47600 FROM s
 UNION ALL SELECT 'each_type_23800',count(*) FILTER(WHERE signal_type='structural')=23800 AND count(*) FILTER(WHERE signal_type='temporal')=23800 FROM s
 UNION ALL SELECT 'null_status',NOT EXISTS(SELECT 1 FROM o WHERE (metric_value IS NULL)=(metric_status='computed'))
 UNION ALL SELECT 'real_not_imputed',count(*)=4760 AND bool_and(metric_value IS NULL AND metric_status='method_unapproved') FROM o WHERE metric_code='real'
 UNION ALL SELECT 'sirius_no_structural',NOT EXISTS(SELECT 1 FROM s WHERE region_id='R033' AND signal_type='structural' AND decision<>'not_evaluable')
 UNION ALL SELECT 'sirius_no_temporal',NOT EXISTS(SELECT 1 FROM s WHERE region_id='R033' AND signal_type='temporal' AND decision<>'not_evaluable')
 UNION ALL SELECT 'no_prior_2021',NOT EXISTS(SELECT 1 FROM s WHERE year=2021 AND signal_type='temporal' AND decision<>'not_evaluable')
 UNION ALL SELECT 'reference_grain',NOT EXISTS(SELECT 1 FROM refs WHERE peer_run<>p_id OR peer_visible IS NULL OR (metric_id,section_code,budget_type_id)<>(peer_metric,peer_section,peer_budget) OR peer_status<>'computed')
 UNION ALL SELECT 'structural_scope_and_cluster',NOT EXISTS(SELECT 1 FROM refs r JOIN dds.region_cluster x ON (x.model_id,x.region_id)=(r.model_id,r.region_id) JOIN dds.region_cluster y ON (y.model_id,y.region_id)=(r.model_id,r.peer) WHERE r.signal_type='structural' AND (r.year<>r.peer_year OR r.region_id=r.peer OR NOT r.allow_structural OR NOT r.allow_cross_source OR NOT r.peer_structural OR NOT r.peer_cross OR x.cluster_no IS DISTINCT FROM y.cluster_no OR x.cluster_no IS NULL))
 UNION ALL SELECT 'radius_cap',NOT EXISTS(SELECT 1 FROM refs CROSS JOIN a WHERE signal_type='structural' AND reference_distance>(a.params->>'radius')::numeric)
 UNION ALL SELECT 'temporal_previous',NOT EXISTS(SELECT 1 FROM refs WHERE signal_type='temporal' AND (region_id<>peer OR peer_year<>year-1 OR NOT allow_temporal))
 UNION ALL SELECT 'reference_counts',NOT EXISTS(SELECT 1 FROM s LEFT JOIN counts USING(observation_id,signal_type) WHERE baseline_count<>coalesce(n,0))
 UNION ALL SELECT 'exact_k_for_evaluable',NOT EXISTS(SELECT 1 FROM s CROSS JOIN a WHERE signal_type='structural' AND decision IN ('signal','no_signal') AND baseline_count<>(a.params->>'k')::integer)
 UNION ALL SELECT 'median',NOT EXISTS(SELECT 1 FROM s JOIN counts USING(observation_id,signal_type) WHERE baseline_value IS NOT NULL AND abs(baseline_value-med)>greatest(1,abs(baseline_value))*1e-12)
 UNION ALL SELECT 'delta_formula',NOT EXISTS(SELECT 1 FROM s WHERE absolute_delta IS DISTINCT FROM metric_value-baseline_value)
 UNION ALL SELECT 'relative_formula',NOT EXISTS(SELECT 1 FROM s WHERE relative_delta_pct IS DISTINCT FROM CASE WHEN baseline_value>0 THEN 100*(metric_value/baseline_value-1) END)
 UNION ALL SELECT 'threshold_rule',NOT EXISTS(SELECT 1 FROM s CROSS JOIN a WHERE decision IN ('signal','no_signal') AND (relative_delta_pct IS NULL OR (decision='signal')<>(abs(relative_delta_pct)>=(a.params->>'threshold_pct')::numeric)))
 UNION ALL SELECT 'lineage_expense',NOT EXISTS(SELECT 1 FROM o LEFT JOIN lineage l ON (l.run_id,l.ods_version_id)=(o.run_id,o.expense_ods_version_id) WHERE l.ods_version_id IS NULL)
 UNION ALL SELECT 'money_only_nominal',NOT EXISTS(SELECT 1 FROM s WHERE metric_id<>1 AND money_impact_rub IS NOT NULL)
 UNION ALL SELECT 'percapita_scope',NOT EXISTS(SELECT 1 FROM o WHERE metric_id=3 AND NOT allow_cross_source AND metric_value IS NOT NULL)
 )
 SELECT name,CASE WHEN ok THEN 'PASS' ELSE 'FAIL' END FROM checks ORDER BY name;
$$;
COMMIT;
