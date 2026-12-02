/*==============================================================================
 Lab 10 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- Exercise 1
WITH ov AS (SELECT order_id, loyalty_tier, SUM(revenue) AS value FROM sales GROUP BY order_id, loyalty_tier)
SELECT loyalty_tier,
       ROUND(AVG(value), 2) AS mean, ROUND(MEDIAN(value), 2) AS median,
       ROUND(STDDEV_SAMP(value), 2) AS std_dev,
       ROUND(PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY value), 2) AS p95,
       ROUND(AVG(value) - MEDIAN(value), 2) AS mean_minus_median      -- larger = more right skew
FROM ov GROUP BY loyalty_tier ORDER BY mean_minus_median DESC;

-- Exercise 2
WITH ov AS (SELECT order_id, SUM(revenue) AS value FROM sales GROUP BY order_id)
SELECT ROUND(PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY value), 2) AS exact_p95,
       ROUND(APPROX_PERCENTILE(value, 0.95), 2)                      AS approx_p95
FROM ov;

-- Exercise 3
SELECT channel,
       ROUND(SUM(IFF(order_month = '2026-09-01', revenue, 0))) AS sep,
       ROUND(SUM(IFF(order_month = '2026-10-01', revenue, 0))) AS oct,
       ROUND(SUM(IFF(order_month = '2026-10-01', revenue, -revenue))) AS change
FROM sales WHERE region = 'West' AND order_month IN ('2026-09-01', '2026-10-01')
GROUP BY channel ORDER BY change;
SELECT category,
       ROUND(SUM(IFF(order_month = '2026-10-01', revenue, -revenue))) AS change
FROM sales WHERE region = 'West' AND order_month IN ('2026-09-01', '2026-10-01')
GROUP BY category ORDER BY change;
-- The drop is concentrated in Mobile and spread across all categories. A cause
-- that hits one channel but every product (such as a broken app release) fits;
-- a pricing or supply problem would show up in specific categories instead.

-- Exercise 4
WITH first_order AS (
    SELECT customer_id, DATE_TRUNC('month', MIN(order_date)) AS cohort_month
    FROM orders GROUP BY customer_id
),
cohort AS (SELECT customer_id FROM first_order WHERE cohort_month = '2025-03-01'),
activity AS (
    SELECT DISTINCT o.customer_id,
           DATEDIFF(month, '2025-03-01'::DATE, DATE_TRUNC('month', o.order_date)) AS month_n
    FROM orders o JOIN cohort c ON c.customer_id = o.customer_id
)
SELECT month_n,
       COUNT(*) AS active_customers,
       ROUND(100 * COUNT(*) / (SELECT COUNT(*) FROM cohort), 1) AS pct_active
FROM activity
WHERE month_n BETWEEN 0 AND 12
GROUP BY month_n ORDER BY month_n;

-- Exercise 5
WITH s AS (
    SELECT session_id, ANY_VALUE(device) AS device,
           MIN(IFF(event_type = 'view',     event_ts, NULL)) AS t_view,
           MIN(IFF(event_type = 'cart',     event_ts, NULL)) AS t_cart,
           MIN(IFF(event_type = 'checkout', event_ts, NULL)) AS t_checkout,
           MIN(IFF(event_type = 'purchase', event_ts, NULL)) AS t_purchase
    FROM web_events GROUP BY session_id
)
SELECT device,
       COUNT(*) AS sessions,
       COUNT_IF(t_cart > t_view AND t_checkout > t_cart AND t_purchase > t_checkout) AS purchases,
       ROUND(100 * purchases / sessions, 2) AS conversion_pct
FROM s GROUP BY device;

-- Exercise 6
WITH c AS (
    SELECT category,
           SUM(IFF(order_month = '2026-09-01', quantity, 0)) AS units_sep,
           SUM(IFF(order_month = '2026-10-01', quantity, 0)) AS units_oct,
           SUM(IFF(order_month = '2026-09-01', revenue, 0))  AS rev_sep,
           SUM(IFF(order_month = '2026-10-01', revenue, 0))  AS rev_oct
    FROM sales WHERE order_month IN ('2026-09-01', '2026-10-01')
    GROUP BY category
)
SELECT category,
       ROUND(rev_oct - rev_sep, 2)                                         AS change,
       ROUND((units_oct - units_sep) * (rev_sep / units_sep), 2)           AS volume_effect,
       ROUND((rev_oct / units_oct - rev_sep / units_sep) * units_oct, 2)   AS price_effect,
       ROUND(volume_effect + price_effect - change, 2)                     AS check_should_be_0
FROM c ORDER BY change;

-- Exercise 8 (geospatial, optional)
WITH cities (city, lat, lon) AS (SELECT * FROM VALUES
    ('Duluth', 46.7867, -92.1005), ('Fargo', 46.8772, -96.7898),
    ('Des Moines', 41.5868, -93.6250), ('Chicago', 41.8781, -87.6298)),
hub AS (SELECT ST_MAKEPOINT(-93.2650, 44.9778) AS pt)
SELECT c.city,
       ROUND(ST_DISTANCE(ST_MAKEPOINT(c.lon, c.lat), hub.pt) / 1000) AS km_from_hub,
       ST_DWITHIN(ST_MAKEPOINT(c.lon, c.lat), hub.pt, 400000)        AS within_400_km
FROM cities c CROSS JOIN hub
ORDER BY km_from_hub;
-- Expect roughly: Duluth ~220 km, Fargo ~345 km and Des Moines ~378 km (within
-- 400 km), Chicago ~571 km (outside). ST_MAKEPOINT takes longitude first.
