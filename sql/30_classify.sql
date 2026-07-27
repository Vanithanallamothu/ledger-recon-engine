-- sql/30_classify.sql
-- Turn the match result into a single reconciliation ledger: one row per item,
-- each tagged with a break category. Unmatched rows are classified in priority
-- order so every ledger and sub-ledger entry lands in exactly one bucket.
--
-- Categories:
--   MATCHED_EXACT        same day, amounts equal
--   MATCHED_ROUNDING     same day, amounts within tolerance band
--   MATCHED_TIMING       matched across the timing window
--   DUPLICATE_SL         unmatched sub-ledger row that duplicates a matched key
--   AMOUNT_MISMATCH      lone unmatched GL and SL in one account and day,
--                        amounts outside tolerance
--   MISSING_IN_SUBLEDGER GL entry with no sub-ledger counterpart
--   MISSING_IN_GL        sub-ledger entry with no GL counterpart

DROP TABLE IF EXISTS recon_result;

CREATE TABLE recon_result AS
SELECT
    CASE
        WHEN m.match_type = 'TIMING'          THEN 'MATCHED_TIMING'
        WHEN abs(g.amount - s.amount) = 0      THEN 'MATCHED_EXACT'
        ELSE 'MATCHED_ROUNDING'
    END                        AS item_type,
    g.gl_id, s.sl_id,
    g.cost_center, g.currency,
    g.amount                   AS gl_amount,
    s.amount                   AS sl_amount,
    g.post_date                AS gl_date,
    s.post_date                AS sl_date,
    m.gl_truth, m.sl_truth
FROM matches m
JOIN gl_stg g ON g.gl_id = m.gl_id
JOIN sl_stg s ON s.sl_id = m.sl_id;

CREATE OR REPLACE TEMP TABLE gl_unmatched AS
SELECT * FROM gl_stg WHERE gl_id NOT IN (SELECT gl_id FROM matches);
CREATE OR REPLACE TEMP TABLE sl_unmatched AS
SELECT * FROM sl_stg WHERE sl_id NOT IN (SELECT sl_id FROM matches);

-- (B) duplicates: unmatched sub-ledger row whose key equals a matched key.
CREATE OR REPLACE TEMP TABLE matched_sl_keys AS
SELECT DISTINCT cost_center, currency, sl_amount AS amount, sl_date AS post_date
FROM recon_result
WHERE sl_id IS NOT NULL;

INSERT INTO recon_result
SELECT 'DUPLICATE_SL', NULL, u.sl_id, u.cost_center, u.currency,
       NULL, u.amount, NULL, u.post_date, NULL, u.truth_txn_id
FROM sl_unmatched u
WHERE EXISTS (
    SELECT 1 FROM matched_sl_keys k
    WHERE k.cost_center = u.cost_center AND k.currency = u.currency
      AND k.amount = u.amount AND k.post_date = u.post_date
);

DELETE FROM sl_unmatched
WHERE sl_id IN (SELECT sl_id FROM recon_result WHERE item_type = 'DUPLICATE_SL');

-- (C) amount mismatch: a (cost_center, currency, post_date) cell holding exactly
-- one unmatched GL and one unmatched SL. Unambiguous pairing, so the amount gap
-- is a value break rather than two unrelated one-sided items.
CREATE OR REPLACE TEMP TABLE mismatch_cells AS
WITH gcnt AS (SELECT cost_center, currency, post_date, count(*) AS gn
              FROM gl_unmatched GROUP BY 1,2,3),
     scnt AS (SELECT cost_center, currency, post_date, count(*) AS sn
              FROM sl_unmatched GROUP BY 1,2,3)
SELECT g.cost_center, g.currency, g.post_date
FROM gcnt g
JOIN scnt s USING (cost_center, currency, post_date)
WHERE g.gn = 1 AND s.sn = 1;

INSERT INTO recon_result
SELECT 'AMOUNT_MISMATCH', gu.gl_id, su.sl_id, gu.cost_center, gu.currency,
       gu.amount, su.amount, gu.post_date, su.post_date, gu.truth_txn_id, su.truth_txn_id
FROM mismatch_cells c
JOIN gl_unmatched gu USING (cost_center, currency, post_date)
JOIN sl_unmatched su USING (cost_center, currency, post_date);

DELETE FROM gl_unmatched WHERE gl_id IN (SELECT gl_id FROM recon_result WHERE item_type='AMOUNT_MISMATCH');
DELETE FROM sl_unmatched WHERE sl_id IN (SELECT sl_id FROM recon_result WHERE item_type='AMOUNT_MISMATCH');

-- (D) remaining one-sided items
INSERT INTO recon_result
SELECT 'MISSING_IN_SUBLEDGER', gl_id, NULL, cost_center, currency,
       amount, NULL, post_date, NULL, truth_txn_id, NULL
FROM gl_unmatched;

INSERT INTO recon_result
SELECT 'MISSING_IN_GL', NULL, sl_id, cost_center, currency,
       NULL, amount, NULL, post_date, NULL, truth_txn_id
FROM sl_unmatched;

INSERT INTO run_log (stage, row_count, detail)
SELECT 'classify.items', count(*), 'total reconciliation items' FROM recon_result;
