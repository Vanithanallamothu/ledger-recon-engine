-- sql/41_report_aging.sql
-- Age every break by how many days its posting predates the reconciliation
-- as-of date. Aged breaks are the ones auditors care about: a 90+ day
-- unreconciled item is a control finding, not a timing quirk.

CREATE OR REPLACE VIEW recon_aging AS
WITH breaks AS (
    SELECT item_type,
           coalesce(gl_date, sl_date) AS item_date,
           abs(coalesce(gl_amount, 0) - coalesce(sl_amount, 0)) AS diff_value,
           datediff('day', coalesce(gl_date, sl_date), getvariable('as_of_date')) AS age_days
    FROM recon_result
    WHERE item_type NOT LIKE 'MATCHED%'
)
SELECT
    CASE
        WHEN age_days <= 30  THEN '0-30'
        WHEN age_days <= 60  THEN '31-60'
        WHEN age_days <= 90  THEN '61-90'
        ELSE '90+'
    END AS age_bucket,
    count(*)              AS break_count,
    round(sum(diff_value), 2) AS break_value
FROM breaks
GROUP BY 1
ORDER BY 1;
