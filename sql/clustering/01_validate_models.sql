-- PostgreSQL 18, read-only. Select the latest fitted NC/NCF of run 1.
-- Replace run_id=1 with the run selected by Python; optionally constrain model_id IN (...).
WITH m AS (
 SELECT DISTINCT ON (model_code) * FROM dds.clustering_model
 WHERE run_id=1 AND model_code IN ('NC','NCF') AND model_status='fitted'
 ORDER BY model_code,model_id DESC
), f AS (SELECT f.*,d.source_field,d.method_version FROM dds.model_feature f JOIN m USING(model_id) JOIN dds.dim_indicator d USING(indicator_id)),
a AS (SELECT a.* FROM dds.region_cluster a JOIN m USING(model_id)),
v AS (SELECT v.* FROM dds.model_feature_value v JOIN m USING(model_id)),
c AS (SELECT c.* FROM dds.cluster c JOIN m USING(model_id)),
z AS (SELECT z.* FROM dds.cluster_centroid z JOIN m USING(model_id)),
raw AS (
 SELECT m.model_id,f.feature_no,a.region_id,a.assignment_status,d.value,d.value_status AS source_status,
        CASE WHEN f.transform_code='ln' AND d.value>0 THEN ln(d.value) WHEN f.transform_code='identity' THEN d.value END AS expected_transformed,
        f.center,f.scale
 FROM m JOIN f USING(model_id) JOIN a USING(model_id)
 LEFT JOIN dds.fact_regional_indicator d ON d.run_id=m.run_id AND d.year=m.base_year AND d.region_id=a.region_id AND d.indicator_id=f.indicator_id
), checks AS (
SELECT m.model_id,m.model_code,'01_success_snapshot' AS check_name,EXISTS(SELECT 1 FROM dds.load_run r WHERE r.run_id=m.run_id AND status='success') AS ok FROM m
UNION ALL SELECT model_id,model_code,'02_model_metadata',base_year=2021 AND algorithm='Ward' AND random_seed=20261221 AND missing_policy='complete_case_no_imputation' AND feature_spec_version='nc-ncf-proxy-2021-v1' AND code_commit~'^[0-9a-f]{64}$' AND model_artifact_sha256~'^[0-9a-f]{64}$' AND (algorithm_params->>'selected_k')::int BETWEEN 3 AND 8 FROM m
UNION ALL SELECT model_id,model_code,'03_feature_count',(SELECT count(*) FROM f WHERE f.model_id=m.model_id)=CASE WHEN model_code='NC' THEN 6 ELSE 7 END FROM m
UNION ALL SELECT model_id,model_code,'04_feature_catalog',NOT EXISTS(
 SELECT 1 FROM f WHERE f.model_id=m.model_id AND (method_version<>'v1' OR source_field NOT IN ('below_working_age_pct','above_working_age_pct','urban_share_pct','density_land_2021_person_km2','population_annual_mean_thousand','fixed_basket_relative_rf_pct','grp_per_capita_rub') OR (model_code='NC' AND source_field='grp_per_capita_rub') OR transform_code<>CASE WHEN source_field IN ('density_land_2021_person_km2','population_annual_mean_thousand','grp_per_capita_rub') THEN 'ln' ELSE 'identity' END)) FROM m
UNION ALL SELECT model_id,model_code,'05_feature_scale',NOT EXISTS(SELECT 1 FROM f WHERE f.model_id=m.model_id AND (scaling_method<>'median_iqr' OR center IS NULL OR scale IS NULL OR scale<=0)) FROM m
UNION ALL SELECT model_id,model_code,'06_85_regions',(SELECT count(*) FROM a WHERE a.model_id=m.model_id)=85 FROM m
UNION ALL SELECT model_id,model_code,'07_assignment_status',NOT EXISTS(SELECT 1 FROM a WHERE a.model_id=m.model_id AND ((assignment_status='assigned' AND (cluster_no IS NULL OR distance IS NULL OR distance<0)) OR (assignment_status='excluded' AND (cluster_no IS NOT NULL OR distance IS NOT NULL OR reason IS NULL)))) FROM m
UNION ALL SELECT model_id,model_code,'08_feature_grid',(SELECT count(*) FROM v WHERE v.model_id=m.model_id)=85*(SELECT count(*) FROM f WHERE f.model_id=m.model_id) AND NOT EXISTS(SELECT 1 FROM a JOIN f USING(model_id) WHERE a.model_id=m.model_id AND NOT EXISTS(SELECT 1 FROM v WHERE v.model_id=a.model_id AND v.region_id=a.region_id AND v.feature_no=f.feature_no)) FROM m
UNION ALL SELECT model_id,model_code,'09_source_lineage',NOT EXISTS(SELECT 1 FROM raw WHERE raw.model_id=m.model_id AND source_status IS NULL) FROM m
UNION ALL SELECT model_id,model_code,'10_null_no_imputation',NOT EXISTS(SELECT 1 FROM raw JOIN v USING(model_id,region_id,feature_no) WHERE raw.model_id=m.model_id AND (v.value_status='imputed' OR (raw.value IS NULL AND (v.value_status<>'missing' OR v.transformed_value IS NOT NULL OR v.standardized_value IS NOT NULL)) OR (raw.value IS NOT NULL AND (v.transformed_value IS NULL OR (raw.assignment_status='assigned' AND v.value_status<>'observed') OR (raw.assignment_status='excluded' AND v.value_status<>'excluded'))))) FROM m
UNION ALL SELECT model_id,model_code,'11_transform_payload',NOT EXISTS(SELECT 1 FROM raw JOIN v USING(model_id,region_id,feature_no) WHERE raw.model_id=m.model_id AND ((raw.expected_transformed IS NULL)<>(v.transformed_value IS NULL) OR abs(raw.expected_transformed-v.transformed_value)>1e-8*greatest(1,abs(raw.expected_transformed)))) FROM m
UNION ALL SELECT model_id,model_code,'12_scaled_payload',NOT EXISTS(SELECT 1 FROM raw JOIN v USING(model_id,region_id,feature_no) WHERE raw.model_id=m.model_id AND ((raw.assignment_status='assigned' AND (v.standardized_value IS NULL OR abs((v.transformed_value-raw.center)/raw.scale-v.standardized_value)>1e-8)) OR (raw.assignment_status='excluded' AND v.standardized_value IS NOT NULL))) FROM m
UNION ALL SELECT model_id,model_code,'13_median_iqr',NOT EXISTS(
 SELECT 1 FROM f JOIN LATERAL (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY v.transformed_value::double precision) med,percentile_cont(0.75) WITHIN GROUP (ORDER BY v.transformed_value::double precision)-percentile_cont(0.25) WITHIN GROUP (ORDER BY v.transformed_value::double precision) iqr FROM v WHERE v.model_id=f.model_id AND v.feature_no=f.feature_no AND v.value_status='observed') p ON true
 WHERE f.model_id=m.model_id AND (p.med IS NULL OR p.iqr IS NULL OR abs(p.med-f.center::double precision)>1e-8 OR abs(p.iqr-f.scale::double precision)>1e-8)) FROM m
UNION ALL SELECT model_id,model_code,'14_cluster_count',(SELECT count(*) FROM c WHERE c.model_id=m.model_id)=(algorithm_params->>'selected_k')::int AND NOT EXISTS(SELECT 1 FROM c WHERE c.model_id=m.model_id AND NOT EXISTS(SELECT 1 FROM a WHERE a.model_id=c.model_id AND a.cluster_no=c.cluster_no AND assignment_status='assigned')) FROM m
UNION ALL SELECT model_id,model_code,'15_centroid_grid',(SELECT count(*) FROM z WHERE z.model_id=m.model_id)=(SELECT count(*) FROM c WHERE c.model_id=m.model_id)*(SELECT count(*) FROM f WHERE f.model_id=m.model_id) FROM m
UNION ALL SELECT model_id,model_code,'16_centroid_mean',NOT EXISTS(SELECT 1 FROM z JOIN LATERAL (SELECT avg(v.standardized_value) AS value FROM v JOIN a USING(model_id,region_id) WHERE v.model_id=z.model_id AND v.feature_no=z.feature_no AND a.cluster_no=z.cluster_no) s ON true WHERE z.model_id=m.model_id AND (s.value IS NULL OR abs(z.centroid_value-s.value)>1e-8)) FROM m
UNION ALL SELECT model_id,model_code,'17_distance',NOT EXISTS(SELECT 1 FROM a JOIN LATERAL (SELECT sqrt(sum(power(v.standardized_value-z.centroid_value,2))) AS dist FROM v JOIN z USING(model_id,feature_no) WHERE v.model_id=a.model_id AND v.region_id=a.region_id AND z.cluster_no=a.cluster_no) s ON true WHERE a.model_id=m.model_id AND a.assignment_status='assigned' AND (s.dist IS NULL OR abs(a.distance-s.dist)>1e-8)) FROM m
UNION ALL SELECT model_id,model_code,'18_sirius_scope',(SELECT count(*) FROM dds.scope_guard s WHERE s.run_id=m.run_id AND s.region_id='R033' AND NOT allow_structural AND NOT allow_cross_source)=4 FROM m
UNION ALL SELECT model_id,model_code,'19_ao_scope',(SELECT count(*) FROM dds.dim_region WHERE territory_scope='excludes_autonomous_okrugs' AND region_id IN ('R022','R063'))=2 FROM m
UNION ALL SELECT model_id,model_code,'20_k_candidates',jsonb_array_length(validation_metrics->'candidates')=6 AND (validation_metrics#>>'{selected,k}')::int=(algorithm_params->>'selected_k')::int AND (validation_metrics#>>'{selected,silhouette}')::numeric BETWEEN -1 AND 1 AND (validation_metrics#>>'{selected,ari_mean}')::numeric BETWEEN -1 AND 1 FROM m
UNION ALL SELECT model_id,model_code,'21_counts_metadata',(SELECT count(*) FROM a WHERE a.model_id=m.model_id AND assignment_status='assigned')=(validation_metrics->>'assigned')::int AND (SELECT count(*) FROM a WHERE a.model_id=m.model_id AND assignment_status='excluded')=(validation_metrics->>'excluded')::int FROM m
UNION ALL SELECT model_id,model_code,'22_two_specifications',(SELECT count(*) FROM m)=2 FROM m
)
SELECT model_id,model_code,check_name,CASE WHEN ok IS TRUE THEN 'PASS' ELSE 'FAIL' END AS result FROM checks ORDER BY model_code,check_name;
