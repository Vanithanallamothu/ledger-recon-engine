# ADR-0002: Staged equi-joins instead of a single tolerance band join

## Status
Accepted.

## Context
Matching allows two tolerances at once: an amount band (for rounding and small
FX residue) and a timing window (for postings a few days apart). The obvious
implementation is one join keyed on cost center and currency with inequality
predicates for both the amount band and the date window. That join is quadratic
inside each account partition. Measured on this dataset it ran the reconciliation
in 1.2s at 100k rows but 60s at 1M, and projecting forward it would not finish the
12M target in a reasonable window.

## Options considered
1. **Single band join.** Simplest to read, one statement. Does not scale; the
   inequality predicates force a nested-loop within each partition.
2. **External sort-merge with a moving window.** Scales well but is complex to
   express in SQL and hard for a reviewer to verify.
3. **Staged equi-joins (chosen).** Decompose the one fuzzy join into three joins
   that each key on an equality: exact same-day same-amount, same-day with the
   amount band applied inside the account-and-day cell, and same-amount with the
   date window applied inside the account-and-amount cell. Every join is a hash
   join.

## Decision
Produce match candidates from three equi-join passes, then resolve them to a
one-to-one assignment. Keep tolerances in `config/`, not in the join predicates.

## Consequences
Positive: reconciliation at 1M dropped from 60s to under 6s and 12M completes in
about 170s, all with identical classification output (the assertion suite did not
change). Negative and explicit: an entry that differs in BOTH amount and posting
date at the same time is not produced as a candidate by any single equality pass,
so it is reported as a break rather than auto-matched. That is an accepted scope
boundary, documented in the README Pivot; the trigger to revisit it is a real
dataset where combined amount-and-date drift is common enough to matter.
