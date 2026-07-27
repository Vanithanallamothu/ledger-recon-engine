-- sql/print_reports.sql
-- Human-readable reconciliation output.
.print
.print === Reconciliation headline ===
SELECT * FROM recon_headline;
.print === Breakdown by category ===
SELECT * FROM recon_summary;
.print === Aging of breaks (as of config as_of_date) ===
SELECT * FROM recon_aging;
