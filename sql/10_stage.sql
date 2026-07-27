-- sql/10_stage.sql
-- Normalize both sources into a common shape before matching. Recon breaks are
-- often caused by trivial formatting drift (case, whitespace, currency code),
-- so cleansing happens here, once, rather than being scattered through the
-- matching predicates.

CREATE OR REPLACE VIEW gl_stg AS
SELECT gl_id,
       upper(trim(cost_center)) AS cost_center,
       upper(trim(currency))    AS currency,
       amount,
       post_date,
       source_ref,
       truth_txn_id
FROM gl_entries;

CREATE OR REPLACE VIEW sl_stg AS
SELECT sl_id,
       upper(trim(cost_center)) AS cost_center,
       upper(trim(currency))    AS currency,
       amount,
       post_date,
       source_ref,
       truth_txn_id
FROM subledger_entries;

INSERT INTO run_log (stage, row_count, detail)
SELECT 'stage.gl', count(*), 'normalized gl rows' FROM gl_stg;
INSERT INTO run_log (stage, row_count, detail)
SELECT 'stage.sl', count(*), 'normalized sl rows' FROM sl_stg;
