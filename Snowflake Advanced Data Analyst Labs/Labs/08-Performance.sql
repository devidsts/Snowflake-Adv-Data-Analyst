/*==============================================================================
 Lab 08 · Query performance: profiles, pruning, clustering, caches, SOS, QAS
 SnowPro Advanced: Data Analyst · Module 4.5
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          30 minutes (15 walkthrough, 15 exercises)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 2.5 execution plans, partition pruning, clustering keys,
                  result/metadata/warehouse caches, search optimization,
                  query acceleration
 COST NOTE: step 1 builds a 20-million-row table (1 to 2 minutes on X-Small).
 Search optimization and clustering use serverless credits: section 9 removes them.
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;
ALTER SESSION SET USE_CACHED_RESULT = FALSE;     -- measure real work in this lab

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Two copies of a big fact: one loaded in date order, one in random order
CREATE OR REPLACE TABLE sales_big_sorted AS
SELECT DATEADD(minute, SEQ4() % 960000, '2025-01-01'::TIMESTAMP_NTZ)   AS sale_ts,
       UNIFORM(1, 2000, RANDOM(11))                                    AS customer_id,
       UNIFORM(1, 60, RANDOM(12))                                      AS product_id,
       ARRAY_CONSTRUCT('North','South','East','West','Central')[UNIFORM(0, 4, RANDOM(13))]::VARCHAR AS region,
       'C' || LPAD(UNIFORM(1, 5000000, RANDOM(14))::VARCHAR, 8, '0')    AS coupon_code,
       ROUND(UNIFORM(100, 20000, RANDOM(15)) / 100, 2)                 AS amount
FROM TABLE(GENERATOR(ROWCOUNT => 20000000))
ORDER BY sale_ts;                         -- rows land in micro-partitions in date order

CREATE OR REPLACE TABLE sales_big_random AS
SELECT * FROM sales_big_sorted ORDER BY RANDOM();   -- same rows, dates scattered across partitions

-- 2. Pruning: the same query on both tables
SELECT COUNT(*), SUM(amount) FROM sales_big_sorted WHERE sale_ts >= '2026-10-01' AND sale_ts < '2026-10-08';
SELECT COUNT(*), SUM(amount) FROM sales_big_random WHERE sale_ts >= '2026-10-01' AND sale_ts < '2026-10-08';

-- Open each Query Profile and compare "Partitions scanned" with "Partitions
-- total" on the TableScan operator. The sorted table skips almost everything;
-- the random one reads almost everything. Same rows, same answer.

-- 3. Clustering metadata explains why
SELECT SYSTEM$CLUSTERING_INFORMATION('sales_big_sorted', '(sale_ts)');
SELECT SYSTEM$CLUSTERING_INFORMATION('sales_big_random', '(sale_ts)');
-- Look at average_depth: low (near 1) = well clustered; high = overlapping
-- partitions that all have to be read.

-- 4. The plan before running: EXPLAIN
EXPLAIN
SELECT region, SUM(amount)
FROM sales_big_sorted
WHERE sale_ts >= '2026-10-01'
GROUP BY region;
-- partitionsAssigned vs partitionsTotal shows pruning before any data is read.

-- 5. Things that defeat pruning: functions on the filtered column
SELECT COUNT(*) FROM sales_big_sorted WHERE TO_CHAR(sale_ts, 'YYYY-MM') = '2026-10';   -- weak pruning
SELECT COUNT(*) FROM sales_big_sorted WHERE sale_ts >= '2026-10-01' AND sale_ts < '2026-11-01';  -- strong pruning

-- 6. Column pruning: Snowflake stores columns separately
SELECT * FROM sales_big_sorted WHERE sale_ts >= '2026-10-01' LIMIT 100000;
SELECT sale_ts, amount FROM sales_big_sorted WHERE sale_ts >= '2026-10-01' LIMIT 100000;
-- Compare "Bytes scanned" in the two profiles.

-- 7. Search optimization: point lookups on a high-cardinality column
SELECT * FROM sales_big_random WHERE coupon_code = 'C00123456';
-- Partitions scanned: nearly all. Ask what search optimization would cost:
SELECT SYSTEM$ESTIMATE_SEARCH_OPTIMIZATION_COSTS('citrusmart.lab.sales_big_random', 'EQUALITY(coupon_code)');

ALTER TABLE sales_big_random ADD SEARCH OPTIMIZATION ON EQUALITY(coupon_code);
DESCRIBE SEARCH OPTIMIZATION ON sales_big_random;
-- The search access path builds in the background (minutes). Check progress:
SHOW TABLES LIKE 'SALES_BIG_RANDOM' ->> SELECT "search_optimization", "search_optimization_progress" FROM $1;
-- When progress reaches 100, rerun the lookup and compare partitions scanned.

-- 8. Query acceleration: is a query eligible to offload work?
SELECT region, product_id, COUNT(*) AS n, SUM(amount) AS total
FROM sales_big_random
WHERE amount > 150
GROUP BY region, product_id;

SELECT PARSE_JSON(SYSTEM$ESTIMATE_QUERY_ACCELERATION(LAST_QUERY_ID())) AS qas_estimate;
-- status = eligible / ineligible; estimatedQueryTimes shows the expected time at
-- each scale factor. Enable on a warehouse with:
--   ALTER WAREHOUSE analyst_wh SET ENABLE_QUERY_ACCELERATION = TRUE
--                                  QUERY_ACCELERATION_MAX_SCALE_FACTOR = 4;
-- (Gen2 standard warehouses have it on by default.)

-- 9. Clean up serverless features so they stop costing credits
ALTER TABLE sales_big_random DROP SEARCH OPTIMIZATION;
ALTER SESSION SET USE_CACHED_RESULT = TRUE;

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Run SELECT COUNT(*), MIN(sale_ts), MAX(sale_ts) on SALES_BIG_RANDOM.
-- How many partitions does it scan, and why?
-- YOUR ANSWER:


-- Exercise 2: Add a clustering key on SALE_TS to SALES_BIG_RANDOM. Check
-- SHOW TABLES for its "cluster_by" and "automatic_clustering" values. Then
-- suspend automatic clustering so it stops spending credits. (Reclustering in
-- the background takes time; you are not expected to wait for it.)
-- YOUR ANSWER:


-- Exercise 3: Write a filter on SALES_BIG_SORTED for "all of October 2026" that
-- prunes well, and one using DATE_TRUNC that may prune less. Compare the
-- partitions scanned in both profiles.
-- YOUR ANSWER:


-- Exercise 4: A GROUP BY on 20 million rows with a big result can spill to
-- local or remote storage on an X-Small warehouse. Run
--   SELECT customer_id, coupon_code, SUM(amount) FROM sales_big_random GROUP BY 1, 2;
-- and look for "Bytes spilled to local storage" in the profile. What would you
-- change first: the query or the warehouse size? Explain in a comment.
-- YOUR ANSWER:


-- Exercise 5: From SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY, list your 5 slowest
-- queries today with partitions scanned and total. (ACCOUNT_USAGE can lag by up
-- to 45 minutes; use INFORMATION_SCHEMA.QUERY_HISTORY_BY_USER if it is empty.)
-- YOUR ANSWER:


-- Exercise 6: Drop SALES_BIG_SORTED and SALES_BIG_RANDOM when you are done.
-- YOUR ANSWER:
