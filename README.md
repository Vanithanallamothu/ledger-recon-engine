# ledger-recon-engine

**Tolerance-aware reconciliation engine that matches a general ledger against a sub-ledger and classifies every break, reconciling 12 million entries per side in about 170 seconds on a laptop with no cluster.**

![ci](https://github.com/Vanithanallamothu/ledger-recon-engine/actions/workflows/ci.yml/badge.svg)
![assertions](https://img.shields.io/badge/assertions-15%2F15%20passing-brightgreen)
![match accuracy](https://img.shields.io/badge/break%20classification-100%25%20vs%20ground%20truth%20(10k)-blue)
![engine](https://img.shields.io/badge/engine-DuckDB-yellow)
![license](https://img.shields.io/badge/license-MIT-green)

## What this solves

- **Manual tie-outs miss timing and rounding.** A two-tolerance matcher (amount band plus a timing window) auto-clears same-day rounding and postings that land a few days apart, so only real exceptions reach a human.
- **Breaks get lumped into one "unreconciled" pile.** Every unmatched item is classified as duplicate, amount mismatch, or one-sided missing, and aged into 0-30 / 31-60 / 61-90 / 90+ day buckets, so the 90+ pile becomes a specific work list.
- **Recon scripts fall over on volume.** The engine reconciles 12M entries per side in about 170 seconds in a single process, verified in the included benchmark.

## Executive summary

Month-end reconciliation between a general ledger and a sub-ledger is slow because the two systems rarely share a clean key. The same economic event shows up with a different document reference, a posting date a day or two apart, and a sub-cent rounding or FX difference. Analysts spend the close hunting for those near-matches by hand, and genuine breaks hide inside the noise. In the 10,000 transaction demo included here, 700 of 10,100 items are true breaks worth about 14.0 million in unreconciled value, and 352 of them are already more than 90 days old.

This engine treats reconciliation as a set problem and solves it in SQL. It normalizes both sources, generates match candidates from three hash equi-join passes (exact same-day, same-day within an amount tolerance band, and same-amount within a timing window), then resolves those candidates into a strict one-to-one matching so no posting is ever counted twice. Whatever does not match is classified into duplicate, amount mismatch, or one-sided missing, and aged against a configurable as-of date.

On the included 10k demo the engine reaches a 93.07 percent match rate and classifies 100 percent of the injected breaks correctly, scored against a ground-truth label the matcher never sees (300 amount mismatches at 100 percent precision and recall, 100 duplicates, 200 missing in the ledger, 100 missing in the sub-ledger). At scale it reconciles 1 million entries per side in 5.6 seconds and 12 million in 170 seconds. All numbers come from the runs captured in `benchmark/results/timings.csv`.

## Architecture

```mermaid
flowchart TD
    GL[gl_entries] --> STG1[gl_stg: normalize cost center and currency]
    SL[subledger_entries] --> STG2[sl_stg: normalize cost center and currency]
    STG1 --> M{match: 3 equi-join passes}
    STG2 --> M
    M -->|exact same-day| C[match_candidates]
    M -->|same-day within amount band| C
    M -->|same-amount within timing window| C
    C --> R[one-to-one resolve: best per gl, then best per sl]
    R --> MT[matches]
    MT --> CL[classify]
    STG1 -. unmatched .-> CL
    STG2 -. unmatched .-> CL
    CL --> RR[(recon_result: one row per item, one category)]
    RR --> SUM[recon_summary and recon_headline]
    RR --> AGE[recon_aging]
```

The one-to-one resolve is the boundary that protects match integrity: it is where a duplicated sub-ledger posting loses its second assignment and falls through to the break report instead of silently inflating the match rate.

## Tech stack

| Technology | Role in this project | Why chosen here |
|---|---|---|
| DuckDB | Executes the entire pipeline directly from `.sql` files | Reconciliation is set-based; DuckDB gives vectorized, parallel hash joins over 12M rows in one process with no server (see ADR-0001) |
| SQL (standalone files) | All matching, classification, and reporting logic | The logic is the artifact a finance reviewer can read and audit; nothing hides in application code |
| Make | Single entry point for run, test, and benchmark | Keeps the run contract explicit and identical locally and in CI |
| GitHub Actions | Runs the assertion suite on every push | Gates merges on the reconciliation invariants holding |

## Quickstart

Prerequisites: the DuckDB CLI (v1.1.3 or later) and `make`.

```bash
# install DuckDB CLI (Linux example)
curl -sL https://github.com/duckdb/duckdb/releases/download/v1.1.3/duckdb_cli-linux-amd64.zip -o duckdb.zip
unzip duckdb.zip && sudo mv duckdb /usr/local/bin/

# clone and run the reconciliation on 200k synthetic transactions
git clone https://github.com/Vanithanallamothu/ledger-recon-engine.git
cd ledger-recon-engine
make run N=200000

# run the assertion suite
make test

# reproduce the scaling benchmark (writes benchmark/results/timings.csv)
make bench
```

`make run` prints the reconciliation headline, the category breakdown, and the break-aging report. Change `N` to reconcile more or fewer transactions.

## Performance under load

Methodology: the benchmark generates N synthetic transactions per side, then times ingest (generate plus normalize) and reconciliation (match plus classify plus report) as separate phases so the numbers reflect the engine's real work and not data synthesis. Single process, DuckDB 1.1.3. Reproduce with `make bench`.

```mermaid
xychart-beta
    title "Reconciliation time vs volume (per side)"
    x-axis [100k, 1M, 5M, 12M]
    y-axis "Reconcile seconds" 0 --> 180
    bar [0.58, 5.63, 42.07, 170.28]
```

| Rows per side | Ingest (s) | Reconcile (s) | Reconcile rows/sec | Match rate |
|---|---|---|---|---|
| 100,000 | 0.42 | 0.58 | 339,641 | 92.63% |
| 1,000,000 | 3.26 | 5.63 | 351,972 | 90.38% |
| 5,000,000 | 16.19 | 42.07 | 235,305 | 90.38% |
| 12,000,000 | 43.14 | 170.28 | 139,532 | 90.38% |

Throughput holds near 350k rows/sec through 1M, then falls to about 140k by 12M. The knee comes from the same-day rounding pass, which joins within each account-and-day cell: as volume rises those cells hold more rows and that one pass does more work per cell. The reported match rate also dips slightly at higher volume because denser cells make a fraction of amount-mismatch pairs ambiguous, and the classifier conservatively reports those as two one-sided breaks rather than risk a false pairing.

## Architecture Decision Records

- [ADR-0001: DuckDB as the execution engine, not a Python or Spark runtime](docs/adr/0001-duckdb-over-application-runtime.md)
- [ADR-0002: Staged equi-joins instead of a single tolerance band join](docs/adr/0002-staged-equijoins-over-band-join.md)

## Intentionally out of scope

An entry that differs in BOTH amount and posting date at the same time is deliberately not auto-matched. Each of the three matching passes keys on one equality (same day, or same amount), which is exactly what keeps the engine linear enough to reach 12M. A posting that drifted on both axes at once produces no candidate and is reported as a break for manual review. The trigger to add a fourth, bounded fuzzy pass is a real dataset where combined amount-and-date drift is common enough to matter; until then, reporting it as an exception is the safe default.

## Security and compliance

- No secrets are required or stored; the engine runs against local tables and Parquet files. The production path reads from and writes to object storage, where access is via the platform's IAM role rather than embedded credentials.
- Reconciliation parameters (tolerances, timing window, as-of date) live in `config/recon_config.sql` and are overridable at runtime, so no business rule is hardcoded in the matching logic.
- The `run_log` table records row counts per stage as an audit trail. It records counts and stage names only, never entry-level financial detail, so the log itself is safe to retain and ship.
- CI pins the DuckDB CLI to a specific release rather than latest, so a run is reproducible.

## Failure modes

- **Duplicate posting on one side.** Detected by the one-to-one resolve; the extra copy is classified `DUPLICATE_SL` rather than absorbed into the match rate. This is the exact bug that the war story below is about.
- **A cell too dense to pair unambiguously.** When an account-and-day cell holds more than one unmatched item on each side, the classifier does not guess; it reports the items as one-sided missing rather than assert a false amount mismatch. Recovery is to narrow the tolerance or enrich the key with a document reference.
- **Empty or single-sided input.** Every ledger row still lands in exactly one bucket; a side with no counterpart becomes entirely `MISSING_IN_GL` or `MISSING_IN_SUBLEDGER`, which the edge-case tests in `tests/edge_cases.sql` verify directly.
- **Volume beyond one machine.** DuckDB is single-node. Past the point where a run no longer fits comfortably in memory, the operationalization path is to partition by period and reconcile in batches, or move to the Parquet-on-object-store route noted in ADR-0001.

## Hardest problem solved

The first matcher used a straightforward join and reported a match rate that looked too good. On inspection the match table held more rows than there were distinct matched ledger entries, and one general-ledger row was matching two sub-ledger rows at once. The root cause was that the join had no one-to-one constraint, so a duplicated sub-ledger posting matched the same ledger entry twice. Both copies were counted as matched, which both inflated the match rate and, worse, hid the duplicate from the break report entirely: the thing an auditor most wants to see was the thing the bug erased.

The diagnostic was a single query comparing match-row count to distinct matched ids, plus a check for the maximum number of sub-ledger rows mapped to any one ledger row, which came back as two. The fix assigns a single best counterpart per side: rank candidates by match quality, keep the best per ledger id, then the best per sub-ledger id. The losing duplicate then falls through to classification and is reported as `DUPLICATE_SL`. Fixed in commit [51333a3](../../commit/51333a3); the assertion suite now guards it with `gl_one_to_one` and `sl_one_to_one`.

## Future work

- Add an optional bounded fuzzy pass for combined amount-and-date drift, gated behind a config flag so the linear default stays intact.
- Accept a real document-reference column when present and use it as a first exact pass, which would raise precision on dense cells.
- Emit the break report as partitioned Parquet for direct load into a BI layer (Power BI or Tableau) rather than console output.
- Track match rate and 90+ day break value as the two metrics to watch after each close; a falling match rate or a growing aged pile is the early signal that an upstream feed changed.
- Before production use: wire the source tables to the real GL and sub-ledger extracts, and add a reconciliation sign-off step that snapshots `recon_result` per period.
