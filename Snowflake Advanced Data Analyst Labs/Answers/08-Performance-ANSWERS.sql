/*==============================================================================
 Lab 08 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- Exercise 1
SELECT COUNT(*), MIN(sale_ts), MAX(sale_ts) FROM sales_big_random;
-- 0 partitions: COUNT, MIN and MAX with no filter come from micro-partition
-- metadata, so the clustering of the table does not matter.

-- Exercise 2
ALTER TABLE sales_big_random CLUSTER BY (sale_ts);
SHOW TABLES LIKE 'SALES_BIG_RANDOM' ->> SELECT "cluster_by", "automatic_clustering" FROM $1;
ALTER TABLE sales_big_random SUSPEND RECLUSTER;
-- Automatic clustering is a serverless service billed in credits. It pays off on
-- large tables that are queried far more often than they change, filtered on
-- the clustering key.

-- Exercise 3
SELECT COUNT(*) FROM sales_big_sorted
WHERE sale_ts >= '2026-10-01' AND sale_ts < '2026-11-01';            -- range on the raw column
SELECT COUNT(*) FROM sales_big_sorted
WHERE DATE_TRUNC('month', sale_ts) = '2026-10-01';                    -- function on the column
-- Snowflake can prune some expressions like DATE_TRUNC, but a plain range on the
-- column is the reliable pattern. Compare "Partitions scanned" in both profiles.

-- Exercise 4
SELECT customer_id, coupon_code, SUM(amount) FROM sales_big_random GROUP BY 1, 2;
-- First ask whether the query needs that grain (millions of output groups). If it
-- does, a larger warehouse gives more memory and removes the spill; remote
-- spilling in particular is a strong signal to size up.

-- Exercise 5
SELECT query_id, LEFT(query_text, 60) AS query_text,
       total_elapsed_time / 1000 AS seconds,
       partitions_scanned, partitions_total, bytes_spilled_to_local_storage
FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
WHERE user_name = CURRENT_USER()
  AND start_time >= CURRENT_DATE()
ORDER BY total_elapsed_time DESC
LIMIT 5;

-- Exercise 6
DROP TABLE IF EXISTS sales_big_sorted;
DROP TABLE IF EXISTS sales_big_random;
