/*==============================================================================
 Lab 04 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- Exercise 1
SELECT table_name, column_name
FROM citrusmart.information_schema.columns
WHERE table_schema = 'ANALYTICS' AND comment IS NULL
ORDER BY table_name, ordinal_position;

-- Exercise 2
SELECT COUNT(*) AS rows_, COUNT(DISTINCT customer_id) AS distinct_ids FROM customers;   -- equal = unique
SELECT COUNT(*) AS orphan_orders
FROM orders o
WHERE NOT EXISTS (SELECT 1 FROM customers c WHERE c.customer_id = o.customer_id);       -- 0

-- Exercise 3
SELECT DISTINCT product_id FROM sales WHERE order_month = '2026-09-01'
MINUS
SELECT DISTINCT product_id FROM sales WHERE order_month = '2026-10-01';
-- (Often empty: every product sells every month. An empty result is a valid answer.)

-- Exercise 4
SELECT o.order_id, oi.product_id, oi.unit_price AS charged,
       ph.list_price AS price_30_days_earlier,
       oi.unit_price - ph.list_price AS change
FROM (SELECT order_id, order_date, DATEADD(day, -30, order_ts) AS ts_30_days_earlier
      FROM orders) o                    -- MATCH_CONDITION compares columns, so compute the shifted time first
JOIN order_items oi ON oi.order_id = o.order_id
ASOF JOIN price_history ph
    MATCH_CONDITION (o.ts_30_days_earlier >= ph.effective_ts)
    ON oi.product_id = ph.product_id
WHERE o.order_date = '2026-10-15'
  AND oi.unit_price > ph.list_price
ORDER BY change DESC;

-- Exercise 5
WITH frozen_daily AS (
    SELECT region, order_date, SUM(revenue) AS revenue
    FROM sales
    WHERE category = 'Frozen'
    GROUP BY region, order_date
)
SELECT f.region,
       ROUND(AVG(IFF(w.precip_in > 0, f.revenue, NULL)), 2) AS avg_rainy_day,
       ROUND(AVG(IFF(w.precip_in = 0, f.revenue, NULL)), 2) AS avg_dry_day
FROM frozen_daily f
JOIN citrusmart.partner.region_weather w
  ON w.region = f.region AND w.weather_date = f.order_date
GROUP BY f.region
ORDER BY f.region;
-- The synthetic weather is independent of sales, so the two averages are close:
-- a useful reminder that joining data does not create a relationship.

-- Exercise 6 (example; the database name depends on what you entered at Get)
-- SHOW TABLES IN DATABASE snowflake_public_data_free;
-- SELECT * FROM snowflake_public_data_free.<schema>.<table> LIMIT 10;
