-- config/recon_config.sql
-- Central reconciliation parameters. Nothing about tolerance or windows is
-- hardcoded inside the matching logic; every knob lives here and is loaded
-- with `.read config/recon_config.sql` at the start of a run.
--
-- Override at runtime without editing this file, for example:
--   duckdb recon.duckdb -c "SET VARIABLE amount_tolerance = 0.05;" ...

-- Absolute amount tolerance in currency units. Two entries whose amounts differ
-- by no more than this are treated as an amount match (covers rounding and
-- sub-cent FX residue). GL vs sub-ledger recon typically uses a small band
-- rather than exact equality.
SET VARIABLE amount_tolerance = 0.02;

-- Relative amount tolerance as a fraction of the larger amount, applied in
-- addition to the absolute band so large-value entries get a proportional band.
SET VARIABLE amount_tolerance_pct = 0.0005;

-- Timing window in days. An otherwise-identical entry posted within this many
-- days on the opposite side is classified as a timing difference, not a break.
SET VARIABLE timing_window_days = 3;

-- As-of date used for aging buckets on unmatched items.
SET VARIABLE as_of_date = DATE '2026-01-31';
