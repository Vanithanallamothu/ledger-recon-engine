-- sql/pipeline.sql
-- Full reconciliation pipeline in run order. Set n_txn before reading this file
-- to control data volume, for example:
--   { echo "SET VARIABLE n_txn=1000000;"; cat sql/pipeline.sql; } | duckdb recon.duckdb
.read config/recon_config.sql
.read sql/00_schema.sql
.read sql/01_generate_data.sql
.read sql/10_stage.sql
.read sql/20_match.sql
.read sql/30_classify.sql
.read sql/40_report_summary.sql
.read sql/41_report_aging.sql
