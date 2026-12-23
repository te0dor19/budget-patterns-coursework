SELECT analysis_run_id,model_id,params,status FROM dmt.analysis_run ORDER BY analysis_run_id;
SELECT a.analysis_run_id,q.* FROM dmt.analysis_run a CROSS JOIN LATERAL dmt.quality(a.analysis_run_id) q WHERE a.status='success';
SELECT analysis_run_id,signal_type,metric_code,decision,count(*) FROM dmt.v_all_signals GROUP BY 1,2,3,4 ORDER BY 1,2,3,4;
-- Select one explicit analysis_run_id for interpretation, not all sensitivity runs combined.
SELECT analysis_run_id,region_name,year,section_name,metric_code,metric_value,baseline_value,baseline_count,relative_delta_pct,decision
 FROM dmt.v_structural_signals WHERE decision='signal' AND metric_code='share' ORDER BY analysis_run_id,abs(relative_delta_pct) DESC LIMIT 50;
SELECT s.analysis_run_id,s.region_name,s.year,s.section_code,s.metric_code,s.metric_value,b.region_name AS peer,b.metric_value AS peer_value,r.peer_rank,r.peer_distance,r.reference_distance
 FROM dmt.v_structural_signals s JOIN dmt.signal_reference_member r USING(observation_id,signal_type)
 JOIN dmt.v_expense_metrics b ON b.observation_id=r.reference_observation_id
 WHERE s.section_code='0700' AND s.metric_code='share' ORDER BY s.analysis_run_id,s.region_id,s.year,r.peer_rank LIMIT 50;
