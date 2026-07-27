# ledger-recon-engine
# Pure-SQL reconciliation pipeline run on DuckDB. No application runtime.

N  ?= 200000        # number of truth transactions to synthesize
DB ?= recon.duckdb

.PHONY: run test bench clean

## run: build data at N rows, run the pipeline, print the reports
run:
	@rm -f $(DB) $(DB).wal
	@{ echo "SET VARIABLE n_txn=$(N);"; cat sql/pipeline.sql; cat sql/print_reports.sql; } | duckdb $(DB)

## test: run the SQL assertion suite
test:
	@bash tests/run_tests.sh

## bench: run the reconciliation at increasing volumes and capture timings
bench:
	@bash benchmark/run_benchmark.sh

## clean: remove the working database
clean:
	@rm -f $(DB) $(DB).wal
