-- tests/edge_cases.sql
-- Degenerate-input checks that back the claims in the README Failure Modes
-- section. Instead of the generator, a tiny hand-built dataset exercises the
-- exact edge cases: a clean pair, a ledger-only row, a sub-ledger-only row, and
-- a duplicated sub-ledger posting. Runs stage, match, and classify, then asserts
-- conservation and correct bucketing.

.read config/recon_config.sql
.read sql/00_schema.sql

-- Clean pair (should match exactly)
INSERT INTO gl_entries VALUES (1,'CC0001','USD',100.00, DATE '2025-09-01','GL-1',1);
INSERT INTO subledger_entries VALUES (1,'CC0001','USD',100.00, DATE '2025-09-01','SL-1',1);
-- Ledger-only row (missing in sub-ledger)
INSERT INTO gl_entries VALUES (2,'CC0002','USD',250.00, DATE '2025-09-02','GL-2',2);
-- Sub-ledger-only row (missing in ledger)
INSERT INTO subledger_entries VALUES (3,'CC0003','EUR',75.00, DATE '2025-09-03','SL-3',3);
-- Duplicate: one ledger row, two identical sub-ledger rows
INSERT INTO gl_entries VALUES (4,'CC0004','GBP',400.00, DATE '2025-09-04','GL-4',4);
INSERT INTO subledger_entries VALUES (4,'CC0004','GBP',400.00, DATE '2025-09-04','SL-4',4);
INSERT INTO subledger_entries VALUES (5,'CC0004','GBP',400.00, DATE '2025-09-04','SL-4-DUP',4);

.read sql/10_stage.sql
.read sql/20_match.sql
.read sql/30_classify.sql

DROP TABLE IF EXISTS edge_results;
CREATE TABLE edge_results (test_name VARCHAR, passed BOOLEAN);

-- conservation on both sides even with degenerate input
INSERT INTO edge_results SELECT 'edge_gl_conservation',
  (SELECT count(DISTINCT gl_id) FROM recon_result WHERE gl_id IS NOT NULL)
    = (SELECT count(*) FROM gl_entries);
INSERT INTO edge_results SELECT 'edge_sl_conservation',
  (SELECT count(DISTINCT sl_id) FROM recon_result WHERE sl_id IS NOT NULL)
    = (SELECT count(*) FROM subledger_entries);

-- the clean pair matched
INSERT INTO edge_results SELECT 'edge_clean_matched',
  (SELECT item_type FROM recon_result WHERE gl_id=1) = 'MATCHED_EXACT';
-- ledger-only row is missing in sub-ledger
INSERT INTO edge_results SELECT 'edge_gl_only',
  (SELECT item_type FROM recon_result WHERE gl_id=2) = 'MISSING_IN_SUBLEDGER';
-- sub-ledger-only row is missing in ledger
INSERT INTO edge_results SELECT 'edge_sl_only',
  (SELECT item_type FROM recon_result WHERE sl_id=3) = 'MISSING_IN_GL';
-- duplicate resolves to exactly one match and one duplicate break
INSERT INTO edge_results SELECT 'edge_dup_one_match',
  (SELECT count(*) FROM recon_result WHERE item_type='MATCHED_EXACT' AND gl_id=4) = 1
  AND (SELECT count(*) FROM recon_result WHERE item_type='DUPLICATE_SL') = 1;

.print
.print === Edge-case results ===
SELECT test_name, passed FROM edge_results ORDER BY passed, test_name;
SELECT count(*) FILTER (WHERE NOT passed) AS failures FROM edge_results;
