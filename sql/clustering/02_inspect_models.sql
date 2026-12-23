-- All queries are read-only; replace run_id=1 if needed. Latest fitted per model code.
WITH m AS (SELECT DISTINCT ON(model_code) * FROM dds.clustering_model WHERE run_id=1 AND model_status='fitted' AND model_code IN ('NC','NCF') ORDER BY model_code,model_id DESC)
SELECT m.model_id,m.model_code,m.base_year,m.algorithm,m.algorithm_params->>'selected_k' AS k,m.validation_metrics#>>'{selected,silhouette}' AS silhouette,m.validation_metrics#>>'{selected,ari_mean}' AS stability_ari,
m.validation_metrics->>'nc_ncf_ari' AS nc_ncf_ari,m.validation_metrics->>'assigned' AS assigned,m.validation_metrics->>'excluded' AS excluded,m.model_config_sha256,m.model_artifact_sha256 FROM m ORDER BY model_code;
WITH m AS (SELECT DISTINCT ON(model_code) * FROM dds.clustering_model WHERE run_id=1 AND model_status='fitted' AND model_code IN ('NC','NCF') ORDER BY model_code,model_id DESC)
SELECT m.model_code,c.cluster_no,c.cluster_name,c.description,count(a.region_id) AS size,
 count(a.region_id) FILTER(WHERE s.allow_structural) AS structurally_eligible,
 greatest(count(a.region_id) FILTER(WHERE s.allow_structural)-1,0) AS eligible_peers_for_eligible_target,
 CASE WHEN count(a.region_id) FILTER(WHERE s.allow_structural)>=6 THEN 'candidate benchmark; metric/input gates still required' ELSE 'diagnostic only: <5 other peers' END AS benchmark_status
FROM m JOIN dds.cluster c USING(model_id) JOIN dds.region_cluster a USING(model_id,cluster_no)
JOIN dds.scope_guard s ON s.run_id=m.run_id AND s.region_id=a.region_id AND s.year=m.base_year
GROUP BY m.model_code,c.cluster_no,c.cluster_name,c.description ORDER BY m.model_code,c.cluster_no;
WITH m AS (SELECT DISTINCT ON(model_code) * FROM dds.clustering_model WHERE run_id=1 AND model_status='fitted' AND model_code IN ('NC','NCF') ORDER BY model_code,model_id DESC)
SELECT m.model_code,a.*,r.region_name,s.allow_structural,s.allow_cross_source FROM m JOIN dds.region_cluster a USING(model_id) JOIN dds.dim_region r USING(region_id) JOIN dds.scope_guard s ON s.run_id=m.run_id AND s.region_id=a.region_id AND s.year=m.base_year ORDER BY m.model_code,a.cluster_no,a.region_id;
