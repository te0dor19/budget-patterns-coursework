CREATE SCHEMA IF NOT EXISTS stage;

-- Compatible with the earlier manually suggested DDL.
CREATE TABLE IF NOT EXISTS stage.load_batch (
    batch_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_system text NOT NULL CHECK (source_system IN ('treasury','rosstat')),
    source_file text NOT NULL,
    file_sha256 text,
    started_at timestamptz NOT NULL DEFAULT now(),
    finished_at timestamptz,
    rows_loaded bigint CHECK (rows_loaded >= 0),
    status text NOT NULL DEFAULT 'running' CHECK (status IN ('running','success','failed')),
    error_message text
);
-- A failed attempt can be retried; a successful identical CSV cannot be loaded twice.
CREATE UNIQUE INDEX IF NOT EXISTS load_batch_success_hash_uq
    ON stage.load_batch (source_system, file_sha256) WHERE status = 'success';
