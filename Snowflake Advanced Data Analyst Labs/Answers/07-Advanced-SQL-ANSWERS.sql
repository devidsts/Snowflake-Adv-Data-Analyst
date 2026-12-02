/*==============================================================================
 Lab 07 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- Exercise 1
-- WRONG: every sales line repeats once per web event of the same customer
SELECT ROUND(SUM(s.revenue), 2) AS revenue_wrong
FROM sales s
JOIN web_events w ON w.customer_id = s.customer_id
WHERE s.order_month = '2026-10-01'
  AND w.event_ts >= '2026-10-01' AND w.event_ts < '2026-11-01';
-- CORRECT: aggregate each side to the customer grain first
WITH rev AS (SELECT customer_id, SUM(revenue) AS revenue
             FROM sales WHERE order_month = '2026-10-01' GROUP BY customer_id),
     web AS (SELECT customer_id, COUNT(DISTINCT session_id) AS sessions
             FROM web_events WHERE event_ts >= '2026-10-01' AND event_ts < '2026-11-01'
             GROUP BY customer_id)
SELECT ROUND(SUM(r.revenue), 2) AS revenue_correct, SUM(w.sessions) AS sessions
FROM rev r LEFT JOIN web w ON w.customer_id = r.customer_id;

-- Exercise 2
SELECT DISTINCT o.customer_id
FROM orders o
WHERE YEAR(o.order_date) = 2025
  AND NOT EXISTS (SELECT 1 FROM orders o2
                  WHERE o2.customer_id = o.customer_id AND YEAR(o2.order_date) = 2026);

SELECT customer_id FROM orders WHERE YEAR(order_date) = 2025
MINUS
SELECT customer_id FROM orders WHERE YEAR(order_date) = 2026;

-- Exercise 3
SELECT region, category, ROUND(SUM(revenue), 2) AS revenue
FROM sales
WHERE order_date BETWEEN '2026-07-01' AND '2026-09-30'
GROUP BY region, category
QUALIFY ROW_NUMBER() OVER (PARTITION BY region ORDER BY SUM(revenue) DESC, category) = 1
ORDER BY region;

-- Exercise 4
WITH RECURSIVE reports AS (
    SELECT employee_id, employee_name, title, 0 AS depth
    FROM employees WHERE employee_name = 'Priya Nair'
    UNION ALL
    SELECT e.employee_id, e.employee_name, e.title, r.depth + 1
    FROM employees e JOIN reports r ON e.manager_id = r.employee_id
)
SELECT employee_name, title, depth FROM reports WHERE depth > 0 ORDER BY depth, employee_name;

-- Exercise 5
SELECT series_date, revenue,
       ROUND(AVG(revenue) OVER (ORDER BY series_date ROWS BETWEEN 3 PRECEDING AND 3 FOLLOWING), 2) AS centered_avg_7d,
       ROUND(revenue / AVG(revenue) OVER (ORDER BY series_date ROWS BETWEEN 3 PRECEDING AND 3 FOLLOWING), 2) AS ratio
FROM daily_revenue
WHERE series_date BETWEEN '2026-09-01' AND '2026-09-30'
ORDER BY ratio DESC;
-- 2026-09-21 (the bulk catering day) is far above its neighbours;
-- 2026-09-08 (the payment outage) is far below.
-- Note: filtering to September first means the window cannot see August 31 or
-- October 1; compute the window on the full table and filter afterwards if the
-- edges matter.

-- Exercise 6
SELECT GROUPING_ID(region, category) AS level_id,
       CASE GROUPING_ID(region, category)
            WHEN 0 THEN 'region + category' WHEN 1 THEN 'region' WHEN 2 THEN 'category' ELSE 'grand total' END AS level,
       region, category, ROUND(SUM(revenue), 0) AS revenue
FROM sales
WHERE YEAR(order_date) = 2026
GROUP BY GROUPING SETS ((region, category), (region), (category), ())
ORDER BY level_id, region, category;

-- Exercise 7
SELECT *
FROM (SELECT category, loyalty_tier, quantity FROM sales WHERE order_month = '2026-10-01')
PIVOT (SUM(quantity) FOR loyalty_tier IN ('Bronze', 'Silver', 'Gold')) AS p
ORDER BY category;

-- Exercise 8
WITH gaps AS (
    SELECT customer_id, order_date,
           DATEDIFF(day, LAG(order_date) OVER (PARTITION BY customer_id ORDER BY order_date), order_date) AS gap_days
    FROM (SELECT DISTINCT customer_id, order_date FROM orders)
)
SELECT customer_id, ROUND(AVG(gap_days), 1) AS avg_gap_days, COUNT(*) AS orders
FROM gaps
GROUP BY customer_id
HAVING AVG(gap_days) < 7
ORDER BY avg_gap_days;

-- Exercise 9
SELECT COUNT(DISTINCT order_id)                              AS exact,
       APPROX_COUNT_DISTINCT(order_id)                       AS approx,
       ROUND(100 * (APPROX_COUNT_DISTINCT(order_id) - COUNT(DISTINCT order_id))
                 / COUNT(DISTINCT order_id), 3)              AS pct_error
FROM sales;
-- HyperLogLog's typical relative error is around 1.6%, usually much less on data like this.
