# ADR-0001: DuckDB as the execution engine, not a Python or Spark runtime

## Status
Accepted.

## Context
Reconciliation is a set problem. Every operation here is a join, a group-by, a
window, or an aggregate over two tables. The candidate volume target is up to
12 million entries per side. The engine has to run on an analyst laptop and in
CI with no cluster and no long-lived service, and the logic has to stay legible
to finance reviewers who read SQL but not application code.

## Options considered
1. **pandas in a Python script.** Familiar, but row-oriented, single-threaded on
   joins, and it holds both frames in memory. A 12M by 12M tolerance join is where
   pandas falls over, and the matching logic would live in imperative code that a
   controller cannot audit.
2. **Spark.** Scales, but it is heavy operational baggage for a job that fits on
   one machine. A cluster, a session, and JVM tuning to reconcile 12M rows is the
   wrong amount of machinery, and it fails the "runs in CI in seconds" bar.
3. **DuckDB (chosen).** Embedded, columnar, vectorized, parallel joins, zero
   server. The entire pipeline is `.sql` files it executes directly. It reads and
   writes Parquet natively for the production path, and it installs as a single
   binary in CI.

## Decision
Use DuckDB as the sole execution engine and express all logic in standalone SQL
files. No dataframe library sits between the data and the result.

## Consequences
Positive: the matching logic is the artifact a reviewer reads, joins are
vectorized and parallel out of the box, and the 12M run completes in one process
on a laptop. Negative: DuckDB is single-node, so a genuinely distributed volume
(hundreds of millions of rows streaming continuously) would need a different
engine; the operationalization path in the README notes the Parquet-on-object-store
route before that point is reached.
