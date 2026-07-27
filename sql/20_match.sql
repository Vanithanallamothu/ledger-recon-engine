-- sql/20_match.sql
-- Two-pass tolerance matcher.
-- Pass 1: same-day match within the amount tolerance band (CLEAN, ROUNDING).
-- Pass 2: timing match within timing_window_days for rows still open (TIMING).
-- A pair is amount-matched when the absolute difference is within the greater
-- of the absolute band and the relative band.

DROP TABLE IF EXISTS matches;

-- Pass 1: same-day, amount within tolerance.
CREATE TABLE matches AS
SELECT g.gl_id, s.sl_id, 'SAME_DAY' AS match_type,
       g.truth_txn_id AS gl_truth, s.truth_txn_id AS sl_truth
FROM gl_stg g
JOIN sl_stg s
  ON g.cost_center = s.cost_center
 AND g.currency    = s.currency
 AND g.post_date   = s.post_date
 AND abs(g.amount - s.amount)
       <= greatest(getvariable('amount_tolerance'),
                   getvariable('amount_tolerance_pct') * greatest(g.amount, s.amount));

-- Pass 2: timing difference within the window, for rows not matched same-day.
INSERT INTO matches
SELECT g.gl_id, s.sl_id, 'TIMING' AS match_type,
       g.truth_txn_id, s.truth_txn_id
FROM gl_stg g
JOIN sl_stg s
  ON g.cost_center = s.cost_center
 AND g.currency    = s.currency
 AND g.post_date  <> s.post_date
 AND abs(datediff('day', g.post_date, s.post_date)) <= getvariable('timing_window_days')
 AND abs(g.amount - s.amount)
       <= greatest(getvariable('amount_tolerance'),
                   getvariable('amount_tolerance_pct') * greatest(g.amount, s.amount))
WHERE g.gl_id NOT IN (SELECT gl_id FROM matches)
  AND s.sl_id NOT IN (SELECT sl_id FROM matches);

INSERT INTO run_log (stage, row_count, detail)
SELECT 'match.pairs', count(*), 'match rows produced' FROM matches;
