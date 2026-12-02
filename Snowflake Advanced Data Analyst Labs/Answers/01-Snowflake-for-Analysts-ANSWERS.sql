/*==============================================================================
 Lab 01 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- Exercise 1
USE SCHEMA citrusmart.raw;
SHOW TABLES;
USE SCHEMA citrusmart.analytics;

-- Exercise 2
SHOW COLUMNS IN TABLE sales
    ->> SELECT "column_name", PARSE_JSON("data_type"):type::STRING AS data_type
        FROM $1 ORDER BY "column_name";

-- Exercise 3
SELECT MAX(order_ts) FROM orders;                       -- a) metadata-based result
SELECT MAX(order_ts) FROM orders WHERE channel = 'Web'; -- b) scans the table
-- a) is answered from micro-partition metadata (MIN/MAX/COUNT are stored per
-- partition). b) has a filter on another column, so Snowflake must read the
-- rows to know which ones qualify.

-- Exercise 4
SELECT category, ROUND(SUM(revenue), 2) AS revenue
FROM sales
WHERE order_date >= '2026-01-01'
GROUP BY category
ORDER BY revenue DESC;
-- (run it twice)
SELECT LEFT(query_text, 60) AS query_text, total_elapsed_time AS ms, start_time
FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY_BY_SESSION(RESULT_LIMIT => 10))
WHERE query_text ILIKE 'SELECT category%'
ORDER BY start_time;
-- The second run reuses the persisted result (same text, unchanged data, same
-- access), so it takes milliseconds and uses no warehouse compute.

-- Exercise 5
CREATE OR REPLACE TABLE citrusmart.lab.dice AS
SELECT SEQ4() + 1                              AS roll_id,
       UNIFORM(1, 6, HASH(SEQ4(), 'a'))        AS die_a,
       UNIFORM(1, 6, HASH(SEQ4(), 'b'))        AS die_b
FROM TABLE(GENERATOR(ROWCOUNT => 30));

SELECT die_a + die_b AS total, COUNT(*) AS times
FROM citrusmart.lab.dice
GROUP BY total
ORDER BY total;
