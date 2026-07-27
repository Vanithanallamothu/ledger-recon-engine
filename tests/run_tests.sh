#!/usr/bin/env bash
# tests/run_tests.sh
# Build a deterministic 10k reconciliation, then run the assertion suite.
# Exits non-zero if any assertion fails, so CI can gate on it.
set -euo pipefail
cd "$(dirname "$0")/.."

DB="test.duckdb"
rm -f "$DB" "$DB.wal"

OUT="$({ echo "SET VARIABLE n_txn=10000;"; cat sql/pipeline.sql; cat tests/assertions.sql; } \
      | duckdb "$DB" 2>/dev/null)"
echo "$OUT"

# The final query prints the failure count in its own single-column row.
FAILURES="$(echo "$OUT" | grep -A3 'failures' | grep -Eo '[0-9]+' | tail -1)"
rm -f "$DB" "$DB.wal"

if [ "${FAILURES:-1}" -ne 0 ]; then
    echo "TEST SUITE FAILED: ${FAILURES} assertion(s) did not pass"
    exit 1
fi

# Edge-case suite: degenerate inputs (single-sided rows, duplicates).
EDB="edge.duckdb"
rm -f "$EDB" "$EDB.wal"
EOUT="$(cat tests/edge_cases.sql | duckdb "$EDB" 2>/dev/null)"
echo "$EOUT"
EFAIL="$(echo "$EOUT" | grep -A3 'failures' | grep -Eo '[0-9]+' | tail -1)"
rm -f "$EDB" "$EDB.wal"

if [ "${EFAIL:-1}" -ne 0 ]; then
    echo "TEST SUITE FAILED: ${EFAIL} edge-case assertion(s) did not pass"
    exit 1
fi
echo "TEST SUITE PASSED: all assertions green"
