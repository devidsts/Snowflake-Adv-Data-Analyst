/*==============================================================================
 Lab 01 · Snowflake for Analysts: context, caches and query history
 SnowPro Advanced: Data Analyst · Module 2
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          25 minutes (12 walkthrough, 13 exercises)
 Before you start: run Setup/00-Lab-Setup.sql once.
 Exam objectives: 1.1 synthetic data generation · 1.2 DESCRIBE, SHOW, USE and
                  statistics Snowflake maintains · 2.5 result, metadata and
                  warehouse caches · 4.1 set context
 How to run:    in Snowsight open Projects » Workspaces, choose + Add New »
                Upload Files (or paste into a new SQL file). Put the cursor in
                one statement and press Ctrl+Enter (Cmd+Return on a Mac).
==============================================================================*/

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Set and check your context: role, warehouse, database, schema
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

SELECT CURRENT_ROLE(), CURRENT_WAREHOUSE(), CURRENT_DATABASE(), CURRENT_SCHEMA();

-- WHAT TO NOTICE: every query runs in this context. In Workspaces each SQL file
-- also has its own role and warehouse picker at the top of the editor.

-- 2. Discover what exists with SHOW and DESCRIBE (no warehouse needed)
SHOW SCHEMAS IN DATABASE citrusmart;
SHOW TABLES IN SCHEMA citrusmart.analytics;
DESCRIBE TABLE orders;

-- SHOW output can be queried with the pipe operator ->> (or RESULT_SCAN):
SHOW TABLES IN SCHEMA citrusmart.analytics
    ->> SELECT "name", "rows", "bytes", "comment" FROM $1 ORDER BY "rows" DESC;

-- 3. Statistics Snowflake maintains: answered from metadata, no data scanned
SELECT COUNT(*), MIN(order_date), MAX(order_date) FROM orders;

-- Open the Query Profile for that query (Query History » the query » Query
-- Profile, or the profile link under the results). It shows a metadata-based
-- result: no micro-partitions were read and no warehouse time was needed.

-- COUNT(DISTINCT ...) is NOT a metadata statistic. This query has to scan:
SELECT COUNT(DISTINCT customer_id) FROM orders;

-- 4. The result cache: run the same query twice
SELECT region, channel, ROUND(SUM(revenue), 2) AS revenue
FROM sales
GROUP BY region, channel
ORDER BY revenue DESC;

-- Run the statement above again, unchanged. The second run returns in
-- milliseconds and its profile shows that the earlier result was reused: no
-- warehouse time.
-- Results are reused for 24 hours if the query text is identical, the data has
-- not changed and the role can still read the tables.

-- 5. Turn the result cache off to see the warehouse (local disk) cache instead
ALTER SESSION SET USE_CACHED_RESULT = FALSE;

SELECT region, channel, ROUND(SUM(revenue), 2) AS revenue
FROM sales
GROUP BY region, channel
ORDER BY revenue DESC;

-- In the profile, select the TableScan operator and look at
-- "Percentage scanned from cache". A warm warehouse keeps recently read
-- micro-partitions on local SSD; suspending the warehouse clears it.

ALTER SESSION SET USE_CACHED_RESULT = TRUE;

-- 6. Your own query history, from SQL
SELECT query_id, LEFT(query_text, 60) AS query_text, warehouse_size,
       total_elapsed_time / 1000 AS seconds, bytes_scanned
FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION(RESULT_LIMIT => 20))
ORDER BY start_time DESC;

-- The same information is in Monitoring » Query History in the left menu,
-- with filters, the Query Profile and Query Details.

-- 7. Synthetic data generation: GENERATOR, SEQ4, UNIFORM, NORMAL
--    (the whole CITRUSMART dataset was built this way)
SELECT SEQ4()                                    AS n,
       DATEADD(day, SEQ4(), '2026-01-01'::DATE)  AS day,
       UNIFORM(1, 6, RANDOM())                   AS die_roll,            -- different on every run
       UNIFORM(1, 6, HASH(SEQ4(), 'demo'))       AS repeatable_roll,     -- same on every run
       ROUND(NORMAL(100, 15, RANDOM()), 1)       AS normal_value
FROM TABLE(GENERATOR(ROWCOUNT => 10));

-- WHAT TO NOTICE: RANDOM() changes on every run. Passing a fixed expression
-- (here HASH of the row number) makes the "random" values repeatable.

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Switch your context to the CITRUSMART.RAW schema with one USE
-- statement, list its tables, then switch back to CITRUSMART.ANALYTICS.
-- YOUR ANSWER:


-- Exercise 2: Using SHOW COLUMNS and the ->> operator, list the column names and
-- data types of the SALES table, ordered by column name.
-- YOUR ANSWER:


-- Exercise 3: Which of these two queries is answered from metadata? Run both and
-- check each Query Profile. Write the answer in a comment.
--   a) SELECT MAX(order_ts) FROM orders;
--   b) SELECT MAX(order_ts) FROM orders WHERE channel = 'Web';
-- YOUR ANSWER:


-- Exercise 4: Write a query that returns revenue by category for 2026. Run it
-- twice and record the elapsed time of each run from QUERY_HISTORY_BY_SESSION.
-- Explain the difference in a comment.
-- YOUR ANSWER:


-- Exercise 5: Generate a 30-row table LAB.DICE with columns roll_id (1 to 30) and
-- two repeatable dice values die_a and die_b (1 to 6). Then count how often
-- each total (2 to 12) occurs.
-- YOUR ANSWER:


-- Exercise 6 (Snowsight): In Projects » Workspaces, create a folder named
-- "daa-labs", upload this file into it, and pin Monitoring » Query History as
-- a shortcut. Nothing to write here.
