-- sql/01_generate_data.sql
-- Deterministic synthetic recon dataset. No random(): every row is derived from
-- its ordinal id via modulo arithmetic, so the same n_txn always produces the
-- same data and tests are reproducible. Row volume is controlled by the
-- variable n_txn (default 200000), set before .read of this file.
--
-- Category distribution per 100 truth transactions (bucket = i % 100):
--   0-84  CLEAN         identical on both sides
--   85-89 TIMING        sub-ledger posted 2 days later (inside window)
--   90-92 ROUNDING      sub-ledger amount +0.01 (inside tolerance)
--   93-95 AMOUNT_BREAK  sub-ledger amount +37.50 (outside tolerance)
--   96-97 MISSING_IN_GL sub-ledger only
--   98    MISSING_IN_SL general ledger only
--   99    DUP_IN_SL     one GL row, two identical sub-ledger rows

-- fall back to a default if the caller did not set n_txn
SET VARIABLE n_txn = COALESCE(TRY_CAST(getvariable('n_txn') AS BIGINT), 200000);

-- Truth transactions: the economic events that really happened.
CREATE OR REPLACE TEMP TABLE truth_txn AS
WITH s AS (
    SELECT i AS truth_txn_id,
           i % 100                             AS bucket,
           'CC' || lpad(((i * 7) % 4000)::VARCHAR, 4, '0') AS cost_center,
           CASE (i % 5) WHEN 0 THEN 'EUR' WHEN 1 THEN 'GBP' ELSE 'USD' END AS currency,
           -- amounts between ~10.00 and ~50,000.00, deterministic
           round(10 + ((i * 2654435761) % 7000000) / 100.0, 2)::DECIMAL(18,2) AS amount,
           DATE '2025-08-01' + CAST((i % 184) AS INTEGER)  AS post_date
    FROM generate_series(1, getvariable('n_txn')) AS g(i)
)
SELECT *,
       CASE
         WHEN bucket <= 84 THEN 'CLEAN'
         WHEN bucket <= 89 THEN 'TIMING'
         WHEN bucket <= 92 THEN 'ROUNDING'
         WHEN bucket <= 95 THEN 'AMOUNT_BREAK'
         WHEN bucket <= 97 THEN 'MISSING_IN_GL'
         WHEN bucket =  98 THEN 'MISSING_IN_SL'
         ELSE 'DUP_IN_SL'
       END AS category
FROM s;

-- General ledger side: present for every category except MISSING_IN_GL.
INSERT INTO gl_entries (gl_id, cost_center, currency, amount, post_date, source_ref, truth_txn_id)
SELECT truth_txn_id AS gl_id,
       cost_center, currency, amount, post_date,
       'GL-' || lpad(truth_txn_id::VARCHAR, 10, '0') AS source_ref,
       truth_txn_id
FROM truth_txn
WHERE category <> 'MISSING_IN_GL';

-- Sub-ledger side: present for every category except MISSING_IN_SL, with the
-- category-specific discrepancy applied. Base rows first.
INSERT INTO subledger_entries (sl_id, cost_center, currency, amount, post_date, source_ref, truth_txn_id)
SELECT truth_txn_id AS sl_id,
       cost_center, currency,
       CASE category
         WHEN 'ROUNDING'     THEN amount + 0.01
         WHEN 'AMOUNT_BREAK' THEN amount + 37.50
         ELSE amount
       END AS amount,
       CASE category
         WHEN 'TIMING' THEN post_date + 2
         ELSE post_date
       END AS post_date,
       'SL-' || lpad(truth_txn_id::VARCHAR, 10, '0') AS source_ref,
       truth_txn_id
FROM truth_txn
WHERE category <> 'MISSING_IN_SL';

-- Duplicate copy for DUP_IN_SL. Offset the id space to keep sl_id unique.
INSERT INTO subledger_entries (sl_id, cost_center, currency, amount, post_date, source_ref, truth_txn_id)
SELECT truth_txn_id + 1000000000 AS sl_id,
       cost_center, currency, amount, post_date,
       'SL-' || lpad(truth_txn_id::VARCHAR, 10, '0') || '-DUP' AS source_ref,
       truth_txn_id
FROM truth_txn
WHERE category = 'DUP_IN_SL';

INSERT INTO run_log (stage, row_count, detail)
SELECT 'generate.gl', count(*), 'gl_entries rows' FROM gl_entries;
INSERT INTO run_log (stage, row_count, detail)
SELECT 'generate.sl', count(*), 'subledger_entries rows' FROM subledger_entries;
