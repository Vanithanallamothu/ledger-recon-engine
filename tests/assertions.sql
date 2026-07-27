-- tests/assertions.sql
-- Assertions run against a deterministic n_txn=10000 build. Every check writes
-- one row to test_results; the runner fails the build if any row is not passed.

DROP TABLE IF EXISTS test_results;
CREATE TABLE test_results (test_name VARCHAR, passed BOOLEAN, detail VARCHAR);

-- 1. Conservation on the GL side: every GL row is bucketed exactly once.
INSERT INTO test_results
SELECT 'gl_conservation',
       (SELECT count(DISTINCT gl_id) FROM recon_result WHERE gl_id IS NOT NULL)
         = (SELECT count(*) FROM gl_entries),
       'distinct matched+broken gl_ids must equal gl row count';

-- 2. Conservation on the sub-ledger side.
INSERT INTO test_results
SELECT 'sl_conservation',
       (SELECT count(DISTINCT sl_id) FROM recon_result WHERE sl_id IS NOT NULL)
         = (SELECT count(*) FROM subledger_entries),
       'distinct matched+broken sl_ids must equal sl row count';

-- 3. No GL id used in more than one match.
INSERT INTO test_results
SELECT 'gl_one_to_one',
       NOT EXISTS (SELECT 1 FROM matches GROUP BY gl_id HAVING count(*) > 1),
       'no gl_id may match more than one sl_id';

-- 4. No sub-ledger id used in more than one match.
INSERT INTO test_results
SELECT 'sl_one_to_one',
       NOT EXISTS (SELECT 1 FROM matches GROUP BY sl_id HAVING count(*) > 1),
       'no sl_id may match more than one gl_id';

-- 5. Item totals add up.
INSERT INTO test_results
SELECT 'totals_add_up',
       (SELECT matched_items + break_items FROM recon_headline)
         = (SELECT total_items FROM recon_headline),
       'matched + break must equal total items';

-- 6. No unclassified rows.
INSERT INTO test_results
SELECT 'no_null_item_type',
       (SELECT count(*) FROM recon_result WHERE item_type IS NULL) = 0,
       'every reconciliation item must carry a category';

-- 7. Every amount-mismatch item has both sides populated.
INSERT INTO test_results
SELECT 'amount_mismatch_two_sided',
       (SELECT count(*) FROM recon_result
        WHERE item_type = 'AMOUNT_MISMATCH' AND (gl_id IS NULL OR sl_id IS NULL)) = 0,
       'amount mismatch must reference both a gl and an sl row';

-- 8. Deterministic classification counts for the fixed 10k seed.
INSERT INTO test_results
SELECT 'deterministic_counts',
       (SELECT count(*) FROM recon_result WHERE item_type='AMOUNT_MISMATCH') = 300
   AND (SELECT count(*) FROM recon_result WHERE item_type='DUPLICATE_SL') = 100
   AND (SELECT count(*) FROM recon_result WHERE item_type='MISSING_IN_GL') = 200
   AND (SELECT count(*) FROM recon_result WHERE item_type='MISSING_IN_SUBLEDGER') = 100
   AND (SELECT matched_items FROM recon_headline) = 9400,
       'fixed-seed classification counts must not drift';

-- 9. Amount-mismatch precision against ground truth (paired rows share truth id).
INSERT INTO test_results
SELECT 'amount_mismatch_precision',
       (SELECT count(*) FROM recon_result
        WHERE item_type='AMOUNT_MISMATCH' AND gl_truth IS DISTINCT FROM sl_truth) = 0,
       'each detected amount mismatch must pair the same economic transaction';

.print
.print === Test results ===
SELECT test_name, passed FROM test_results ORDER BY passed, test_name;
SELECT count(*) FILTER (WHERE NOT passed) AS failures FROM test_results;
