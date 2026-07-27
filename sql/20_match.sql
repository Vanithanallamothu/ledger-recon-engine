-- sql/20_match.sql
-- Tolerance matcher with one-to-one assignment, built from equi-joins so it
-- scales linearly with volume.
--
-- The candidate set is produced by three hash equi-joins rather than one
-- inequality (band) join. A single "cost_center, currency, amount within band,
-- date within window" join is quadratic inside each account partition and does
-- not scale (measured: 60s at 1M rows, projecting past an hour at 12M). Splitting
-- it into exact, same-day-rounding, and same-amount-timing passes keeps every
-- join on an equality key, so the planner uses hash joins throughout.
--
-- Scope note: an entry that differs in BOTH amount and posting date at once is
-- deliberately not auto-matched; it surfaces as a break for manual review. That
-- trade-off is what makes the linear form possible (see README Pivot).
--
-- Step 2 resolves candidates to a one-to-one matching: keep the best candidate
-- per gl_id, then the best per sl_id. A duplicated posting therefore loses the
-- assignment for its second copy, which then falls through to the break report.

DROP TABLE IF EXISTS match_candidates;

-- Pass 1: exact same-day, same-amount (CLEAN, DUP copies).
CREATE TABLE match_candidates AS
SELECT g.gl_id, s.sl_id, 'SAME_DAY' AS match_type,
       CAST(0 AS DOUBLE) AS amt_diff, 0 AS day_diff,
       g.truth_txn_id AS gl_truth, s.truth_txn_id AS sl_truth
FROM gl_stg g
JOIN sl_stg s
  ON g.cost_center = s.cost_center AND g.currency = s.currency
 AND g.amount = s.amount AND g.post_date = s.post_date;

-- Pass 2: same day, amount within the tolerance band (ROUNDING, small FX).
INSERT INTO match_candidates
SELECT g.gl_id, s.sl_id, 'SAME_DAY',
       abs(g.amount - s.amount), 0,
       g.truth_txn_id, s.truth_txn_id
FROM gl_stg g
JOIN sl_stg s
  ON g.cost_center = s.cost_center AND g.currency = s.currency
 AND g.post_date = s.post_date AND g.amount <> s.amount
 AND abs(g.amount - s.amount)
       <= greatest(getvariable('amount_tolerance'),
                   getvariable('amount_tolerance_pct') * greatest(g.amount, s.amount));

-- Pass 3: same amount, posting date within the timing window (TIMING).
INSERT INTO match_candidates
SELECT g.gl_id, s.sl_id, 'TIMING',
       CAST(0 AS DOUBLE), abs(datediff('day', g.post_date, s.post_date)),
       g.truth_txn_id, s.truth_txn_id
FROM gl_stg g
JOIN sl_stg s
  ON g.cost_center = s.cost_center AND g.currency = s.currency
 AND g.amount = s.amount AND g.post_date <> s.post_date
 AND abs(datediff('day', g.post_date, s.post_date)) <= getvariable('timing_window_days');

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
