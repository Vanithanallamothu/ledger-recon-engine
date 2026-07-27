#!/usr/bin/env bash
# benchmark/run_benchmark.sh
# Measure reconciliation throughput as data volume scales. Ingest (generate +
# stage) and reconciliation (match + classify + report) are timed separately so
# the numbers reflect the engine's real work, not data synthesis. Results are
# written to benchmark/results/timings.csv.
set -euo pipefail
cd "$(dirname "$0")/.."

DB="bench.duckdb"
OUT="benchmark/results/timings.csv"
mkdir -p benchmark/results
echo "n_txn,gl_rows,sl_rows,ingest_seconds,recon_seconds,recon_rows_per_sec,match_rate_pct" > "$OUT"

VOLUMES="${VOLUMES:-100000 1000000 5000000 12000000}"

for N in $VOLUMES; do
    rm -f "$DB" "$DB.wal"

    t0=$(date +%s.%N)
    { echo "SET VARIABLE n_txn=$N;";
      echo ".read config/recon_config.sql";
      echo ".read sql/00_schema.sql";
      echo ".read sql/01_generate_data.sql";
      echo ".read sql/10_stage.sql"; } | duckdb "$DB" >/dev/null 2>&1
    t1=$(date +%s.%N)
    { echo ".read config/recon_config.sql";
      echo ".read sql/20_match.sql";
      echo ".read sql/30_classify.sql";
      echo ".read sql/40_report_summary.sql";
      echo ".read sql/41_report_aging.sql"; } | duckdb "$DB" >/dev/null 2>&1
    t2=$(date +%s.%N)

    read GL SL RATE <<<"$(duckdb "$DB" -noheader -list -separator ' ' -c \
      "SELECT (SELECT count(*) FROM gl_entries),
              (SELECT count(*) FROM subledger_entries),
              (SELECT match_rate_pct FROM recon_headline);" 2>/dev/null)"

    ingest=$(echo "$t1 - $t0" | bc)
    recon=$(echo "$t2 - $t1" | bc)
    rps=$(echo "scale=0; ($GL + $SL) / $recon" | bc)
    printf "%s,%s,%s,%.3f,%.3f,%s,%s\n" "$N" "$GL" "$SL" "$ingest" "$recon" "$rps" "$RATE" | tee -a "$OUT"
done

rm -f "$DB" "$DB.wal"
echo "wrote $OUT"
