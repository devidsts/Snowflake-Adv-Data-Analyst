/*==============================================================================
 Lab 04 · Data discovery, integrity and enrichment
 SnowPro Advanced: Data Analyst · Module 3.3
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          25 minutes (12 walkthrough, 13 exercises)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 1.2 data discovery, set operations, ASOF JOIN · 1.3 enrich
                  with shares, listings and the Marketplace · 1.4 primary keys,
                  parent-child joins, constraints
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Discover columns and descriptions with INFORMATION_SCHEMA
SELECT table_name, column_name, data_type, is_nullable, comment
FROM citrusmart.information_schema.columns
WHERE table_schema = 'ANALYTICS' AND table_name = 'ORDER_ITEMS'
ORDER BY ordinal_position;

SELECT GET_DDL('TABLE', 'citrusmart.analytics.order_items');

-- 2. Grain: what does one row represent? Prove it before you aggregate.
SELECT COUNT(*) AS rows_, COUNT(DISTINCT order_item_id) AS distinct_ids,
       COUNT(DISTINCT order_id || '-' || line_no) AS distinct_order_lines
FROM order_items;

-- 3. On standard tables only NOT NULL and CHECK constraints are enforced;
--    PRIMARY KEY, UNIQUE and FOREIGN KEY are metadata (hybrid tables differ)
SHOW PRIMARY KEYS IN SCHEMA citrusmart.analytics;
SHOW IMPORTED KEYS IN TABLE order_items;          -- foreign keys

CREATE OR REPLACE TABLE citrusmart.lab.pk_demo (id NUMBER PRIMARY KEY, label VARCHAR);
INSERT INTO citrusmart.lab.pk_demo VALUES (1, 'first'), (1, 'duplicate key');
SELECT * FROM citrusmart.lab.pk_demo;              -- both rows are there

-- WHAT TO NOTICE: Snowflake accepts the duplicate. PRIMARY KEY, UNIQUE and
-- FOREIGN KEY document intent (BI tools and the optimizer can use them with
-- RELY), but your queries must check integrity themselves.

-- 4. Parent-child checks: orphans with an anti-join
SELECT COUNT(*) AS items_without_order
FROM order_items oi
LEFT JOIN orders o ON o.order_id = oi.order_id
WHERE o.order_id IS NULL;

-- 5. Set operations for reconciliation
--    Orders that have items vs. orders that exist
SELECT order_id FROM orders
MINUS
SELECT order_id FROM order_items;                  -- orders with no lines (expect none)

SELECT 'orders' AS src, COUNT(*) FROM (SELECT order_id FROM orders INTERSECT SELECT order_id FROM order_items)
UNION ALL
SELECT 'items only', COUNT(*) FROM (SELECT order_id FROM order_items EXCEPT SELECT order_id FROM orders);

-- UNION removes duplicates (a sort or hash step); UNION ALL keeps every row and is cheaper.

-- 6. ASOF JOIN: the price in force at the moment of each order
SELECT o.order_id, o.order_ts, oi.product_id, oi.unit_price AS charged,
       ph.list_price AS shelf_price_then, ph.effective_ts AS price_since
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
ASOF JOIN price_history ph
    MATCH_CONDITION (o.order_ts >= ph.effective_ts)
    ON oi.product_id = ph.product_id
WHERE o.order_date = '2026-10-15'
ORDER BY o.order_id, oi.product_id
LIMIT 20;

-- WHAT TO NOTICE: for each left row, ASOF JOIN picks the single closest right
-- row that satisfies MATCH_CONDITION (here: the latest price change at or before
-- the order). No match keeps the left row with NULLs, like a LEFT OUTER JOIN.

-- 7. Enrich with partner data (PARTNER.REGION_WEATHER stands in for a share)
SELECT d.series_date, w.region, w.avg_temp_f, w.precip_in
FROM daily_revenue d
JOIN citrusmart.partner.region_weather w ON w.weather_date = d.series_date
WHERE d.series_date = '2026-07-04';

SELECT s.region,
       ROUND(CORR(s.revenue_day, w.avg_temp_f), 3) AS temp_revenue_corr
FROM (SELECT region, order_date, SUM(revenue) AS revenue_day
      FROM sales WHERE category = 'Beverages' GROUP BY region, order_date) s
JOIN citrusmart.partner.region_weather w
  ON w.region = s.region AND w.weather_date = s.order_date
GROUP BY s.region
ORDER BY temp_revenue_corr DESC;

-- 8. Sharing your own data: shares hold secure objects by default
CREATE OR REPLACE SECURE VIEW citrusmart.lab.v_region_daily AS
SELECT order_date, region, ROUND(SUM(revenue), 2) AS revenue
FROM citrusmart.analytics.sales
GROUP BY order_date, region;

CREATE OR REPLACE SHARE citrusmart_regional COMMENT = 'Daily revenue by region for partners';
GRANT USAGE ON DATABASE citrusmart TO SHARE citrusmart_regional;
GRANT USAGE ON SCHEMA citrusmart.lab TO SHARE citrusmart_regional;
GRANT SELECT ON VIEW citrusmart.lab.v_region_daily TO SHARE citrusmart_regional;

SHOW SHARES ->> SELECT "kind", "name", "database_name", "to" FROM $1;
DESC SHARE citrusmart_regional;

-- WHAT TO NOTICE: SHOW SHARES lists both directions; the "kind" column says
-- OUTBOUND (you share) or INBOUND (shared with you). Consumers would be added with
-- ALTER SHARE ... ADD ACCOUNTS, or the share published as a private or public
-- listing (Provider Studio in Snowsight). Non-secure views can
-- only be added to a share created with SECURE_OBJECTS_ONLY = FALSE.

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Which columns in CITRUSMART.ANALYTICS have no comment? Return
-- table and column names.
-- YOUR ANSWER:


-- Exercise 2: Prove (or disprove) that CUSTOMERS.CUSTOMER_ID is unique and that
-- every ORDERS.CUSTOMER_ID exists in CUSTOMERS.
-- YOUR ANSWER:


-- Exercise 3: Using a set operator, list the product_ids that were sold in
-- September 2026 but not in October 2026.
-- YOUR ANSWER:


-- Exercise 4: For each order on 2026-10-15, compare the charged unit price with
-- the shelf price that was in force 30 days BEFORE the order. Use ASOF JOIN.
-- Which products got more expensive?
-- YOUR ANSWER:


-- Exercise 5: Join SALES to PARTNER.REGION_WEATHER and compare average daily
-- Frozen revenue on days with rain (precip_in > 0) and without rain, by region.
-- YOUR ANSWER:


-- Exercise 6 (optional, needs Marketplace access): In Snowsight open
-- Marketplace, search "Snowflake Public Data (Free)", select Get and accept the
-- terms. Then find one table in the new database with SHOW TABLES and
-- preview 10 rows. Note: SYSADMIN needs IMPORT SHARE (granted by the setup).
-- YOUR ANSWER:
