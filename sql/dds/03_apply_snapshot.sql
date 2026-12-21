-- First run or scheduled load: select the latest completed source pair.
-- For reproducing a historical snapshot, replace the two max(batch_id) expressions with explicit IDs.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT pg_advisory_xact_lock(182026,1);
SELECT pg_advisory_xact_lock(182026,2);
SELECT * FROM dds.apply_snapshot(
 (SELECT max(batch_id) FROM ods.processed_batch WHERE source_system='treasury'),
 (SELECT max(batch_id) FROM ods.processed_batch WHERE source_system='rosstat'));
COMMIT;
