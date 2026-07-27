-- sql/40_report_summary.sql
-- Reconciliation summary: count and signed value by category, plus the two
-- headline numbers a controller reads first, the match rate and the total
-- unreconciled value.

CREATE OR REPLACE VIEW recon_summary AS
WITH base AS (
    SELECT item_type,
           count(*) AS item_count,
           sum(coalesce(gl_amount, sl_amount)) AS gross_value,
           sum(coalesce(gl_amount, 0) - coalesce(sl_amount, 0)) AS net_difference
    FROM recon_result
    GROUP BY item_type
)
SELECT item_type,
       item_count,
       round(gross_value, 2)    AS gross_value,
       round(net_difference, 2) AS net_difference,
       CASE WHEN item_type LIKE 'MATCHED%' THEN 'matched' ELSE 'break' END AS status
FROM base
ORDER BY status, item_count DESC;

CREATE OR REPLACE VIEW recon_headline AS
SELECT
    (SELECT count(*) FROM recon_result WHERE item_type LIKE 'MATCHED%')            AS matched_items,
    (SELECT count(*) FROM recon_result WHERE item_type NOT LIKE 'MATCHED%')        AS break_items,
    (SELECT count(*) FROM recon_result)                                           AS total_items,
    round(100.0 * (SELECT count(*) FROM recon_result WHERE item_type LIKE 'MATCHED%')
          / (SELECT count(*) FROM recon_result), 2)                               AS match_rate_pct,
    round((SELECT coalesce(sum(abs(coalesce(gl_amount,0) - coalesce(sl_amount,0))), 0)
           FROM recon_result WHERE item_type NOT LIKE 'MATCHED%'), 2)             AS unreconciled_value;
