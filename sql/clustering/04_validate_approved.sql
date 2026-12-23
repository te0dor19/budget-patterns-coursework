-- Inspect all approved immutable fit runs; choose matching code, environment and DDS run.
SELECT m.model_id,m.run_id,m.model_code,m.algorithm,m.algorithm_params->>'selected_k' AS k,m.validation_metrics->'selected'->'sizes' AS sizes,
 m.algorithm_params->'config'->'peer_radius' AS peer_radius,
 CASE WHEN (SELECT count(*) FROM dds.region_cluster a WHERE a.model_id=m.model_id)=85
 AND (SELECT count(*) FROM dds.model_feature_value v WHERE v.model_id=m.model_id)=85*(SELECT count(*) FROM dds.model_feature f WHERE f.model_id=m.model_id)
 AND (SELECT count(*) FROM dds.cluster c WHERE c.model_id=m.model_id)=(m.algorithm_params->>'selected_k')::int
 AND NOT EXISTS(SELECT 1 FROM dds.model_feature_value v JOIN dds.model_feature f USING(model_id,feature_no) WHERE v.model_id=m.model_id AND v.value_status='observed' AND abs(v.standardized_value-(v.transformed_value-f.center)/f.scale*(f.transform_params->>'weight')::numeric)>1e-10)
 THEN 'PASS' ELSE 'FAIL' END AS dq
FROM dds.clustering_model m WHERE m.feature_spec_version='approved-two-level-v1' AND m.model_status='fitted' ORDER BY m.model_id;
