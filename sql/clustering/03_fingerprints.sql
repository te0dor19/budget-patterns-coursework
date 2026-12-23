-- Optional evidence before/after Python --verify-repeat. No DDL or writes.
SELECT 'clustering_model' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.clustering_model x
UNION ALL
SELECT 'model_feature' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.model_feature x
UNION ALL
SELECT 'cluster' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.cluster x
UNION ALL
SELECT 'region_cluster' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.region_cluster x
UNION ALL
SELECT 'model_feature_value' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.model_feature_value x
UNION ALL
SELECT 'cluster_centroid' AS object_name,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(x)::text,E'\n' ORDER BY to_jsonb(x)::text COLLATE "C"),''),'UTF8')),'hex') AS fingerprint FROM dds.cluster_centroid x
ORDER BY object_name;
