-- stockout_analysis.sql
-- Runs on SQLite. Tables loaded by R/03_sql_analysis.R:
--   stockout_events        one row per likely stockout (product, store, dates, lost units, lost revenue)
--   product_store_revenue  one row per product-store with units sold and actual revenue
-- Each query is named with "-- name:" so the R script can save its result.

-- name: overall_summary
SELECT
  COUNT(*)                                        AS stockout_events,
  COUNT(DISTINCT item_id || store_id)             AS product_stores_affected,
  ROUND(SUM(lost_units))                          AS lost_units,
  ROUND(SUM(lost_revenue))                        AS lost_revenue,
  ROUND(AVG(gap_days), 1)                         AS avg_gap_days,
  (SELECT ROUND(SUM(revenue)) FROM product_store_revenue) AS actual_revenue,
  ROUND(100.0 * SUM(lost_revenue) /
        (SELECT SUM(revenue) FROM product_store_revenue), 2) AS lost_pct_of_revenue
FROM stockout_events;

-- name: by_store
SELECT
  e.store_id, e.state_id,
  COUNT(*)                                AS stockout_events,
  ROUND(SUM(e.lost_revenue))              AS lost_revenue,
  r.revenue                               AS actual_revenue,
  ROUND(100.0 * SUM(e.lost_revenue) / r.revenue, 2) AS lost_pct_of_revenue
FROM stockout_events e
JOIN (SELECT store_id, ROUND(SUM(revenue)) AS revenue
      FROM product_store_revenue GROUP BY store_id) r
  ON r.store_id = e.store_id
GROUP BY e.store_id, e.state_id, r.revenue
ORDER BY lost_pct_of_revenue DESC;

-- name: by_state
SELECT
  e.state_id,
  COUNT(*)                                AS stockout_events,
  ROUND(SUM(e.lost_revenue))              AS lost_revenue,
  ROUND(100.0 * SUM(e.lost_revenue) / r.revenue, 2) AS lost_pct_of_revenue
FROM stockout_events e
JOIN (SELECT state_id, SUM(revenue) AS revenue
      FROM product_store_revenue GROUP BY state_id) r
  ON r.state_id = e.state_id
GROUP BY e.state_id, r.revenue
ORDER BY lost_pct_of_revenue DESC;

-- name: by_department
SELECT
  e.cat_id, e.dept_id,
  COUNT(*)                                AS stockout_events,
  ROUND(SUM(e.lost_revenue))              AS lost_revenue,
  ROUND(100.0 * SUM(e.lost_revenue) / r.revenue, 2) AS lost_pct_of_revenue
FROM stockout_events e
JOIN (SELECT dept_id, SUM(revenue) AS revenue
      FROM product_store_revenue GROUP BY dept_id) r
  ON r.dept_id = e.dept_id
GROUP BY e.cat_id, e.dept_id, r.revenue
ORDER BY lost_revenue DESC;

-- name: by_month_of_year
SELECT
  month,
  COUNT(*)                     AS stockout_events,
  ROUND(SUM(lost_revenue))     AS lost_revenue
FROM stockout_events
GROUP BY month
ORDER BY month;

-- name: by_year
SELECT
  year,
  COUNT(*)                     AS stockout_events,
  ROUND(SUM(lost_revenue))     AS lost_revenue
FROM stockout_events
GROUP BY year
ORDER BY year;

-- name: around_holidays
SELECT
  near_event                   AS holiday_or_event,
  COUNT(*)                     AS stockout_events,
  ROUND(SUM(lost_revenue))     AS lost_revenue
FROM stockout_events
WHERE near_event IS NOT NULL AND near_event <> ''
GROUP BY near_event
ORDER BY lost_revenue DESC
LIMIT 10;

-- name: repeat_offenders
SELECT
  item_id, store_id, dept_id,
  COUNT(*)                     AS stockout_events,
  SUM(gap_days)                AS days_out_of_stock,
  ROUND(SUM(lost_revenue))     AS lost_revenue
FROM stockout_events
GROUP BY item_id, store_id, dept_id
ORDER BY lost_revenue DESC
LIMIT 15;

-- name: concentration
-- How much of the lost revenue comes from the worst 10% of affected product-stores?
WITH ps AS (
  SELECT item_id, store_id, SUM(lost_revenue) AS lost
  FROM stockout_events GROUP BY item_id, store_id
),
ranked AS (
  SELECT lost,
         ROW_NUMBER() OVER (ORDER BY lost DESC) AS rn,
         COUNT(*) OVER ()                         AS n
  FROM ps
)
SELECT
  MAX(n)                                                    AS product_stores_affected,
  SUM(CASE WHEN rn <= n * 0.10 THEN 1 ELSE 0 END)           AS top_10pct_count,
  ROUND(100.0 * SUM(CASE WHEN rn <= n * 0.10 THEN lost END) / SUM(lost), 1) AS top_10pct_share_of_lost_revenue
FROM ranked;

-- name: gap_length
SELECT
  CASE WHEN gap_days <= 3  THEN '2-3 days'
       WHEN gap_days <= 7  THEN '4-7 days'
       WHEN gap_days <= 14 THEN '8-14 days'
       ELSE '15-28 days' END     AS gap_length,
  COUNT(*)                       AS stockout_events,
  ROUND(SUM(lost_revenue))       AS lost_revenue
FROM stockout_events
GROUP BY gap_length
ORDER BY MIN(gap_days);
