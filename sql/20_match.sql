-- sql/20_match.sql
-- Tolerance matcher with one-to-one assignment.
--
-- Step 1 builds every candidate pair inside the timing window and amount band.
-- Step 2 resolves candidates to a one-to-one matching so a single ledger entry
-- can never consume more than one counterpart. Without this, a duplicated
-- sub-ledger posting fans out into two "matches" and silently disappears from
-- the break report (see docs/adr and the war story in the README).
--
-- Assignment strategy: greedy best-first. Prefer same-day over timing (smaller
-- day_diff), then the closest amount, then the lowest ids for determinism.
-- Keep the best candidate per gl_id, then the best per sl_id. This is not the
-- globally optimal assignment (that is the assignment problem); it is correct
-- when match conflicts are local, which reconciliation conflicts almost always
-- are, and it runs in one sort rather than an iterative solve.

DROP TABLE IF EXISTS match_candidates;
CREATE TABLE match_candidates AS
SELECT g.gl_id,
       s.sl_id,
       CASE WHEN g.post_date = s.post_date THEN 'SAME_DAY' ELSE 'TIMING' END AS match_type,
       abs(g.amount - s.amount)                            AS amt_diff,
       abs(datediff('day', g.post_date, s.post_date))      AS day_diff,
       g.truth_txn_id AS gl_truth,
       s.truth_txn_id AS sl_truth
FROM gl_stg g
JOIN sl_stg s
  ON g.cost_center = s.cost_center
 AND g.currency    = s.currency
 AND abs(datediff('day', g.post_date, s.post_date)) <= getvariable('timing_window_days')
 AND abs(g.amount - s.amount)
       <= greatest(getvariable('amount_tolerance'),
                   getvariable('amount_tolerance_pct') * greatest(g.amount, s.amount));

DROP TABLE IF EXISTS matches;
CREATE TABLE matches AS
WITH best_per_gl AS (
    SELECT *
    FROM match_candidates
    QUALIFY row_number() OVER (
        PARTITION BY gl_id ORDER BY day_diff, amt_diff, sl_id) = 1
),
best_per_sl AS (
    SELECT *
    FROM best_per_gl
    QUALIFY row_number() OVER (
        PARTITION BY sl_id ORDER BY day_diff, amt_diff, gl_id) = 1
)
SELECT gl_id, sl_id, match_type, gl_truth, sl_truth
FROM best_per_sl;

INSERT INTO run_log (stage, row_count, detail)
SELECT 'match.candidates', count(*), 'candidate pairs before assignment' FROM match_candidates;
INSERT INTO run_log (stage, row_count, detail)
SELECT 'match.pairs', count(*), 'one-to-one matched pairs' FROM matches;
