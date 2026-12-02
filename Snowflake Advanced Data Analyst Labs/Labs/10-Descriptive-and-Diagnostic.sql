/*==============================================================================
 Lab 10 · Descriptive and diagnostic analysis
 SnowPro Advanced: Data Analyst · Module 5.2
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          30 minutes (15 walkthrough, 15 exercises; finish any extras after class)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 3.2 descriptive analysis, ad-hoc exploration in notebooks ·
                  3.3 diagnostic analysis: causes of anomalies and patterns,
                  demographics and relationships, statistics and trends ·
                  4.3 patterns, trends and correlations
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Describe a distribution: order value
WITH order_value AS (
    SELECT order_id, SUM(revenue) AS value FROM sales GROUP BY order_id
)
SELECT COUNT(*)                                        AS orders,
       ROUND(AVG(value), 2)                            AS mean,
       ROUND(MEDIAN(value), 2)                         AS median,
       ROUND(STDDEV_SAMP(value), 2)                    AS std_dev,
       ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY value), 2) AS p25,
       ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY value), 2) AS p75,
       ROUND(PERCENTILE_DISC(0.90) WITHIN GROUP (ORDER BY value), 2) AS p90_disc,
       MIN(value) AS min_value, MAX(value) AS max_value
FROM order_value;

-- WHAT TO NOTICE: mean > median means a right-skewed distribution (a few large
-- orders). PERCENTILE_CONT interpolates; PERCENTILE_DISC returns an actual value.

-- 2. A histogram with WIDTH_BUCKET (chart it in a notebook or a dashboard tile)
WITH order_value AS (SELECT order_id, SUM(revenue) AS value FROM sales GROUP BY order_id)
SELECT WIDTH_BUCKET(value, 0, 300, 15) AS bucket,
       (WIDTH_BUCKET(value, 0, 300, 15) - 1) * 20 AS from_usd,
       COUNT(*) AS orders
FROM order_value
GROUP BY bucket, from_usd
ORDER BY bucket;

-- 3. Relationships: correlation and a regression line
WITH daily AS (
    SELECT s.region, s.order_date, SUM(s.revenue) AS revenue, w.avg_temp_f
    FROM sales s
    JOIN citrusmart.partner.region_weather w ON w.region = s.region AND w.weather_date = s.order_date
    WHERE s.category = 'Beverages'
    GROUP BY s.region, s.order_date, w.avg_temp_f
)
SELECT region,
       ROUND(CORR(revenue, avg_temp_f), 3)          AS corr,
       ROUND(REGR_SLOPE(revenue, avg_temp_f), 3)    AS slope_usd_per_degree,  -- REGR_*(y, x): dependent first
       ROUND(REGR_INTERCEPT(revenue, avg_temp_f), 2) AS intercept,
       ROUND(REGR_R2(revenue, avg_temp_f), 3)       AS r_squared
FROM daily
GROUP BY region
ORDER BY region;

-- WHAT TO NOTICE: the partner weather data is synthetic and independent of
-- sales, so these correlations sit near 0 and R-squared near 0: "no
-- relationship" is a valid finding. For contrast, a strong relationship:
SELECT ROUND(CORR(orders, revenue), 3) AS corr_orders_revenue,
       ROUND(REGR_SLOPE(revenue, orders), 2) AS usd_per_extra_order
FROM daily_revenue;

-- 4. Trend: monthly revenue, growth and a 3-month moving average
WITH m AS (SELECT order_month, SUM(revenue) AS revenue FROM sales GROUP BY order_month)
SELECT order_month, ROUND(revenue) AS revenue,
       ROUND(100 * (revenue / LAG(revenue) OVER (ORDER BY order_month) - 1), 1) AS mom_pct,
       ROUND(AVG(revenue) OVER (ORDER BY order_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)) AS ma_3m
FROM m
ORDER BY order_month;

-- 5. Cohort retention: share of each sign-up month still ordering N months later
WITH first_order AS (
    SELECT customer_id, DATE_TRUNC('month', MIN(order_date)) AS cohort_month
    FROM orders GROUP BY customer_id
),
activity AS (
    SELECT DISTINCT o.customer_id, f.cohort_month,
           DATEDIFF(month, f.cohort_month, DATE_TRUNC('month', o.order_date)) AS month_n
    FROM orders o JOIN first_order f ON f.customer_id = o.customer_id
),
cohort_size AS (SELECT cohort_month, COUNT(*) AS customers FROM first_order GROUP BY cohort_month)
SELECT a.cohort_month, c.customers,
       ROUND(100 * COUNT_IF(a.month_n = 1)  / c.customers, 1) AS m1_pct,
       ROUND(100 * COUNT_IF(a.month_n = 3)  / c.customers, 1) AS m3_pct,
       ROUND(100 * COUNT_IF(a.month_n = 6)  / c.customers, 1) AS m6_pct,
       ROUND(100 * COUNT_IF(a.month_n = 12) / c.customers, 1) AS m12_pct
FROM activity a JOIN cohort_size c ON c.cohort_month = a.cohort_month
WHERE a.cohort_month >= '2025-02-01'          -- January 2025 mixes in members who joined in 2024
GROUP BY a.cohort_month, c.customers
ORDER BY a.cohort_month;

-- 6. Funnel: naive step counts vs. an ordered funnel
-- Naive: count sessions that contain each event type, anywhere in the session
SELECT event_type, COUNT(DISTINCT session_id) AS sessions
FROM web_events GROUP BY event_type
ORDER BY sessions DESC;

-- Ordered: a step only counts if the previous step happened earlier in the session
WITH s AS (
    SELECT session_id,
           MIN(IFF(event_type = 'view',     event_ts, NULL)) AS t_view,
           MIN(IFF(event_type = 'cart',     event_ts, NULL)) AS t_cart,
           MIN(IFF(event_type = 'checkout', event_ts, NULL)) AS t_checkout,
           MIN(IFF(event_type = 'purchase', event_ts, NULL)) AS t_purchase
    FROM web_events GROUP BY session_id
)
SELECT COUNT(t_view)                                                                   AS step1_view,
       COUNT_IF(t_cart > t_view)                                                       AS step2_cart,
       COUNT_IF(t_cart > t_view AND t_checkout > t_cart)                               AS step3_checkout,
       COUNT_IF(t_cart > t_view AND t_checkout > t_cart AND t_purchase > t_checkout)   AS step4_purchase
FROM s;

-- WHAT TO NOTICE: in the naive count, purchase sessions exceed what the ordered
-- funnel allows: about 4% of sessions log steps out of order (a tracking bug).
-- Chaining each step to the one before makes the funnel monotonic.

-- 7. Diagnostic: why did October revenue fall? Start with contribution by segment
WITH m AS (
    SELECT region, channel,
           SUM(IFF(order_month = '2026-09-01', revenue, 0)) AS sep,
           SUM(IFF(order_month = '2026-10-01', revenue, 0)) AS oct
    FROM sales
    WHERE order_month IN ('2026-09-01', '2026-10-01')
    GROUP BY region, channel
)
SELECT region, channel, ROUND(sep) AS sep, ROUND(oct) AS oct, ROUND(oct - sep) AS change,
       ROUND(100 * (oct - sep) / SUM(oct - sep) OVER (), 1) AS pct_of_total_change
FROM m
ORDER BY change
LIMIT 10;

-- 8. Diagnostic: is a change about volume (more/fewer orders) or value (bigger/smaller orders)?
WITH x AS (
    SELECT order_month, region,
           COUNT(DISTINCT order_id) AS orders,
           SUM(revenue) / COUNT(DISTINCT order_id) AS avg_order_value
    FROM sales
    WHERE order_month IN ('2026-09-01', '2026-10-01') AND region = 'West'
    GROUP BY order_month, region
)
SELECT region,
       MAX(IFF(order_month = '2026-09-01', orders, NULL))          AS orders_sep,
       MAX(IFF(order_month = '2026-10-01', orders, NULL))          AS orders_oct,
       ROUND(MAX(IFF(order_month = '2026-09-01', avg_order_value, NULL)), 2) AS aov_sep,
       ROUND(MAX(IFF(order_month = '2026-10-01', avg_order_value, NULL)), 2) AS aov_oct
FROM x GROUP BY region;
-- Revenue = orders x average order value. Compare the two changes: when the
-- order count falls much more than the order value, the problem is volume
-- (fewer orders), which points at access or channel issues rather than prices.

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Compute mean, median, standard deviation and the 95th percentile of
-- order value by loyalty tier. Which tier is most skewed?
-- YOUR ANSWER:


-- Exercise 2: Use APPROX_PERCENTILE to compute the same 95th percentile for all
-- orders and compare it with PERCENTILE_CONT.
-- YOUR ANSWER:


-- Exercise 3: Split the West decline further. Within West, compare September and
-- October revenue by channel, then by category. Which dimension concentrates the
-- drop, and what does that suggest about the cause?
-- YOUR ANSWER:


-- Exercise 4: Build a retention curve for the 2025-03 cohort only: month_n from
-- 0 to 12 and the percentage of the cohort active in each month.
-- YOUR ANSWER:


-- Exercise 5: Funnel conversion by device: for desktop and mobile separately,
-- compute view-to-purchase conversion using the ordered funnel.
-- YOUR ANSWER:


-- Exercise 6: Price and volume effects. For each category, split the September to
-- October revenue change into a volume effect ((units_oct - units_sep) x
-- avg_price_sep) and a price effect ((avg_price_oct - avg_price_sep) x units_oct),
-- where avg_price = revenue / units. Check that the two add up to the change.
-- YOUR ANSWER:


-- Exercise 7 (Snowsight notebook, optional): In Projects » Workspaces, add a
-- notebook, set the role SYSADMIN and warehouse ANALYST_WH, paste the cohort
-- query from section 5 into a SQL cell, and in a Python cell chart one cohort's
-- curve. (Notebooks run on a compute pool; skip if your account has none.)


-- Exercise 8 (geospatial, optional): CitrusMart is opening a distribution hub in
-- Minneapolis (latitude 44.9778, longitude -93.2650). Using the city coordinates
-- below, list each store city's distance from the hub in kilometers, and flag
-- the cities within 400 km. Hint: ST_MAKEPOINT(longitude, latitude),
-- ST_DISTANCE returns meters, ST_DWITHIN(a, b, meters) returns TRUE/FALSE.
--   WITH cities (city, lat, lon) AS (SELECT * FROM VALUES
--       ('Duluth', 46.7867, -92.1005), ('Fargo', 46.8772, -96.7898),
--       ('Des Moines', 41.5868, -93.6250), ('Chicago', 41.8781, -87.6298))
-- YOUR ANSWER:
