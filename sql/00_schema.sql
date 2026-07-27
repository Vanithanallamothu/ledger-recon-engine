-- sql/00_schema.sql
-- Core tables for the reconciliation run. Two independent posting sources
-- (a general ledger and a sub-ledger) plus a run log that records row counts
-- and elapsed time per stage. The run log is the SQL-native equivalent of
-- structured logging: every stage writes one auditable row.

DROP TABLE IF EXISTS gl_entries;
DROP TABLE IF EXISTS subledger_entries;
DROP TABLE IF EXISTS run_log;

-- General ledger postings. source_ref is the GL system's own document id and
-- is deliberately NOT shared with the sub-ledger: real recon has no clean
-- shared key, which is exactly what makes it hard.
CREATE TABLE gl_entries (
    gl_id        BIGINT PRIMARY KEY,
    cost_center  VARCHAR NOT NULL,
    currency     VARCHAR NOT NULL,
    amount       DECIMAL(18,2) NOT NULL,
    post_date    DATE NOT NULL,
    source_ref   VARCHAR NOT NULL,
    -- ground-truth id, populated by the generator ONLY. The matcher never reads
    -- this column; it exists so tests can score matcher precision and recall.
    truth_txn_id BIGINT
);

CREATE TABLE subledger_entries (
    sl_id        BIGINT PRIMARY KEY,
    cost_center  VARCHAR NOT NULL,
    currency     VARCHAR NOT NULL,
    amount       DECIMAL(18,2) NOT NULL,
    post_date    DATE NOT NULL,
    source_ref   VARCHAR NOT NULL,
    truth_txn_id BIGINT
);

CREATE TABLE run_log (
    stage        VARCHAR NOT NULL,
    row_count    BIGINT,
    detail       VARCHAR,
    logged_at    TIMESTAMP DEFAULT now()
);
