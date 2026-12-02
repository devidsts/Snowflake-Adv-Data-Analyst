/*==============================================================================
 Lab 07 · Advanced SQL for analysis
 SnowPro Advanced: Data Analyst · Module 4.3
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          45 minutes (20 walkthrough, 25 exercises)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 2.3 aggregate and validate, analytic and window functions,
                  ranking, grouping, Cartesian joins, subqueries, CTEs, union
                  queries, hierarchical data, sampling, approximation
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Fan-out: joining two child tables to the same parent multiplies rows
SELECT o.order_id,
       COUNT(*)                AS joined_rows,
       SUM(oi.line_amount)     AS revenue_wrong
FROM orders o
JOIN order_items oi    ON oi.order_id = o.order_id
JOIN product_reviews r ON r.customer_id = o.customer_id      -- second child: reviews by the same customer
WHERE o.order_date = '2026-10-15'
GROUP BY o.order_id
ORDER BY joined_rows DESC
LIMIT 5;

-- Fix: aggregate each child to the parent's grain BEFORE joining
WITH items AS (SELECT order_id, SUM(line_amount) AS revenue FROM order_items GROUP BY order_id),
     reviews AS (SELECT customer_id, COUNT(*) AS reviews FROM product_reviews GROUP BY customer_id)
SELECT o.order_id, i.revenue, COALESCE(r.reviews, 0) AS reviews_by_customer
FROM orders o
JOIN items i        ON i.order_id = o.order_id
LEFT JOIN reviews r ON r.customer_id = o.customer_id
WHERE o.order_date = '2026-10-15'
ORDER BY i.revenue DESC
LIMIT 5;

-- 2. The NOT IN trap: one NULL in the subquery and NOT IN returns nothing
CREATE OR REPLACE TEMPORARY TABLE citrusmart.lab.vip (customer_id NUMBER);
INSERT INTO citrusmart.lab.vip VALUES (1), (2), (NULL);

SELECT COUNT(*) AS not_in_result
FROM customers WHERE customer_id NOT IN (SELECT customer_id FROM citrusmart.lab.vip);         -- 0

SELECT COUNT(*) AS not_exists_result
FROM customers c
WHERE NOT EXISTS (SELECT 1 FROM citrusmart.lab.vip v WHERE v.customer_id = c.customer_id);   -- 1998

-- 3. Correlated subquery vs. window function: orders above the customer's average
SELECT o.order_id, o.customer_id, t.order_total
FROM orders o
JOIN (SELECT order_id, SUM(line_amount) AS order_total FROM order_items GROUP BY order_id) t
  ON t.order_id = o.order_id
WHERE t.order_total > (SELECT AVG(t2.order_total)
                       FROM (SELECT oi.order_id, SUM(oi.line_amount) AS order_total
                             FROM order_items oi GROUP BY oi.order_id) t2
                       JOIN orders o2 ON o2.order_id = t2.order_id
                       WHERE o2.customer_id = o.customer_id)
  AND o.customer_id = 42;

-- The same question with a window function: one pass, easier to read
WITH order_totals AS (
    SELECT o.order_id, o.customer_id, SUM(oi.line_amount) AS order_total
    FROM orders o JOIN order_items oi ON oi.order_id = o.order_id
    GROUP BY o.order_id, o.customer_id
)
SELECT order_id, customer_id, order_total
FROM order_totals
WHERE customer_id = 42
QUALIFY order_total > AVG(order_total) OVER (PARTITION BY customer_id);

-- 4. Recursive CTE: walk the org chart
WITH RECURSIVE org AS (
    SELECT employee_id, employee_name, title, manager_id,
           1 AS depth, employee_name::VARCHAR(500) AS path
    FROM employees
    WHERE manager_id IS NULL
    UNION ALL
    SELECT e.employee_id, e.employee_name, e.title, e.manager_id,
           org.depth + 1, org.path || ' > ' || e.employee_name
    FROM employees e
    JOIN org ON e.manager_id = org.employee_id
)
SELECT depth, LPAD('', (depth - 1) * 4, ' ') || employee_name AS org_chart, title, path
FROM org
ORDER BY path;

-- CONNECT BY is Snowflake's other syntax for the same job:
SELECT LEVEL, employee_name, SYS_CONNECT_BY_PATH(employee_name, ' > ') AS path
FROM employees
START WITH manager_id IS NULL
CONNECT BY PRIOR employee_id = manager_id
ORDER BY path;

-- 5. Ranking: ROW_NUMBER vs RANK vs DENSE_RANK on ties
SELECT category, product_name, units,
       ROW_NUMBER() OVER (PARTITION BY category ORDER BY units DESC) AS row_num,
       RANK()       OVER (PARTITION BY category ORDER BY units DESC) AS rnk,
       DENSE_RANK() OVER (PARTITION BY category ORDER BY units DESC) AS dense_rnk
FROM (SELECT category, product_name, ROUND(SUM(quantity), -2) AS units   -- rounded to force ties
      FROM sales GROUP BY category, product_name)
WHERE category = 'Produce'
ORDER BY units DESC;

-- Top-N per group: QUALIFY (the Snowflake way; LIMIT inside a correlated
-- subquery is not supported)
SELECT region, product_name, SUM(revenue) AS revenue
FROM sales
WHERE order_month = '2026-10-01'
GROUP BY region, product_name
QUALIFY ROW_NUMBER() OVER (PARTITION BY region ORDER BY SUM(revenue) DESC) <= 3
ORDER BY region, revenue DESC;

-- 6. Running totals, moving averages and window frames
SELECT series_date, revenue,
       SUM(revenue) OVER (PARTITION BY DATE_TRUNC('month', series_date)
                          ORDER BY series_date
                          ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS month_to_date,
       AVG(revenue) OVER (ORDER BY series_date
                          ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)         AS moving_avg_7d,
       revenue / SUM(revenue) OVER (PARTITION BY DATE_TRUNC('month', series_date)) AS share_of_month
FROM daily_revenue
WHERE series_date BETWEEN '2026-10-01' AND '2026-10-14'
ORDER BY series_date;

-- WHAT TO NOTICE: with ORDER BY and no frame, SUM/AVG use RANGE BETWEEN
-- UNBOUNDED PRECEDING AND CURRENT ROW, which treats tied ORDER BY values as one
-- peer group. Spell out ROWS BETWEEN ... when you mean "rows".

-- 7. LAG and LEAD: month-over-month and year-over-year
WITH monthly AS (
    SELECT DATE_TRUNC('month', series_date) AS month, SUM(revenue) AS revenue
    FROM daily_revenue GROUP BY 1
)
SELECT month, revenue,
       LAG(revenue) OVER (ORDER BY month)                                    AS prev_month,
       ROUND(100 * (revenue / LAG(revenue) OVER (ORDER BY month) - 1), 1)    AS mom_pct,
       LAG(revenue, 12) OVER (ORDER BY month)                                AS same_month_last_year,
       ROUND(100 * (revenue / LAG(revenue, 12) OVER (ORDER BY month) - 1), 1) AS yoy_pct
FROM monthly
ORDER BY month;

-- 8. Subtotals: GROUPING SETS, ROLLUP and CUBE
SELECT region, channel, ROUND(SUM(revenue), 0) AS revenue,
       GROUPING(region) AS g_region, GROUPING(channel) AS g_channel
FROM sales
WHERE order_month = '2026-10-01'
GROUP BY ROLLUP (region, channel)                -- detail, region subtotals, grand total
ORDER BY region NULLS LAST, channel NULLS LAST;

-- CUBE adds channel subtotals across regions; GROUPING SETS lists exactly the
-- combinations you want: GROUP BY GROUPING SETS ((region), (channel), ())

-- 9. PIVOT and UNPIVOT
SELECT *
FROM (SELECT region, channel, revenue FROM sales WHERE order_month = '2026-10-01')
PIVOT (SUM(revenue) FOR channel IN ('Store', 'Web', 'Mobile', 'Partner')) AS p
ORDER BY region;

-- 10. Cartesian join on purpose: a complete date x region grid (no gaps)
SELECT d.series_date, r.region, COALESCE(s.revenue, 0) AS revenue
FROM (SELECT series_date FROM daily_revenue WHERE series_date BETWEEN '2026-10-01' AND '2026-10-07') d
CROSS JOIN (SELECT DISTINCT region FROM customers) r
LEFT JOIN (SELECT order_date, region, SUM(revenue) AS revenue
           FROM sales WHERE category = 'Household' AND channel = 'Partner'
           GROUP BY order_date, region) s
  ON s.order_date = d.series_date AND s.region = r.region
ORDER BY d.series_date, r.region;

-- 11. Sampling and approximation for big data
SELECT COUNT(*) FROM sales SAMPLE (10);                    -- about 10% of rows (Bernoulli)
SELECT COUNT(*) FROM sales SAMPLE SYSTEM (10) SEED (42);   -- about 10% of micro-partition blocks, repeatable
SELECT COUNT(*) FROM sales SAMPLE (100 ROWS);              -- exactly 100 rows

SELECT COUNT(DISTINCT customer_id)                AS exact_customers,
       APPROX_COUNT_DISTINCT(customer_id)         AS approx_customers,    -- HyperLogLog
       MEDIAN(revenue)                            AS exact_median,
       APPROX_PERCENTILE(revenue, 0.5)            AS approx_median
FROM sales;

SELECT APPROX_TOP_K(product_name, 5) AS top_products FROM sales;

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Revenue per order joined to web sessions per customer gives the
-- wrong total. Write the WRONG query (join SALES and WEB_EVENTS on customer_id
-- for October 2026) and the CORRECT one, and show both totals.
-- YOUR ANSWER:


-- Exercise 2: List customers who placed orders in 2025 but never in 2026. Write
-- it once with NOT EXISTS and once with MINUS.
-- YOUR ANSWER:


-- Exercise 3: For each region, return the single best-selling category by
-- revenue in Q3 2026 (ties: pick the category name that sorts first).
-- YOUR ANSWER:


-- Exercise 4: Using a recursive CTE, list everyone who reports (directly or
-- indirectly) to Priya Nair, with their depth below her.
-- YOUR ANSWER:


-- Exercise 5: Show daily revenue for September 2026 with a 7-day centered moving
-- average (3 days before, the day, 3 days after). Which days are far above it?
-- YOUR ANSWER:


-- Exercise 6: Build one result with revenue by (region, category), by region only,
-- by category only, and the grand total for 2026, using GROUPING SETS. Label each
-- row's level with GROUPING_ID.
-- YOUR ANSWER:


-- Exercise 7: Pivot October 2026 units by category (rows) and loyalty tier
-- (columns Bronze, Silver, Gold).
-- YOUR ANSWER:


-- Exercise 8: For each customer, find the number of days between consecutive
-- orders and return the customers whose average gap is under 7 days.
-- YOUR ANSWER:


-- Exercise 9: Compare COUNT(DISTINCT order_id) and APPROX_COUNT_DISTINCT(order_id)
-- on SALES. What is the percentage error?
-- YOUR ANSWER:
