/*==============================================================================
 Lab 06 · Cleaning data, data metric functions, clones and Time Travel
 SnowPro Advanced: Data Analyst · Module 4.2
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          30 minutes (15 walkthrough, 15 exercises)
 Before you start: run Setup/00-Lab-Setup.sql (it grants EXECUTE DATA METRIC
                 FUNCTION and DATA_QUALITY_MONITORING_VIEWER to SYSADMIN).
 Exam objectives: 1.5 cleanse and conform · 2.2 data quality issues,
                  duplicates, nulls, type conversion, clones, data metric
                  functions · 2.3 Time Travel and cloning
 Data metric functions need Enterprise Edition (trial accounts qualify).
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Profile the raw CRM export before touching it
SELECT COUNT(*)                                          AS rows_,
       COUNT(DISTINCT customer_id)                       AS distinct_ids,
       COUNT_IF(email IS NULL)                           AS null_emails,
       COUNT_IF(email = '')                              AS blank_emails,
       COUNT_IF(TRY_TO_DATE(signup_date) IS NULL)        AS dates_not_iso,
       COUNT(DISTINCT region)                            AS region_spellings
FROM citrusmart.raw.customers_raw;

SELECT region, COUNT(*) FROM citrusmart.raw.customers_raw GROUP BY region ORDER BY region;

-- 2. Duplicates: same customer loaded twice. Keep the latest load.
SELECT customer_id, COUNT(*) AS copies
FROM citrusmart.raw.customers_raw
GROUP BY customer_id
HAVING COUNT(*) > 1
ORDER BY customer_id
LIMIT 5;

-- 3. Clean, conform and convert in one step
CREATE OR REPLACE TABLE customers_clean AS
SELECT TO_NUMBER(customer_id)                                  AS customer_id,
       INITCAP(TRIM(full_name))                                AS full_name,
       NULLIF(LOWER(TRIM(email)), '')                          AS email,
       INITCAP(TRIM(region))                                   AS region,
       COALESCE(TRY_TO_DATE(signup_date, 'YYYY-MM-DD'),
                TRY_TO_DATE(signup_date, 'MM/DD/YYYY'),
                TRY_TO_DATE(signup_date, 'DD-MON-YYYY'))       AS signup_date,
       loaded_at
FROM citrusmart.raw.customers_raw
QUALIFY ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY loaded_at DESC) = 1;

SELECT region, COUNT(*) FROM customers_clean GROUP BY region ORDER BY region;
SELECT * FROM customers_clean WHERE signup_date IS NULL;       -- the three 'N/A' rows

-- WHAT TO NOTICE: TRY_TO_DATE returns NULL instead of failing, so COALESCE can
-- try one format after another. QUALIFY filters on a window function, the
-- standard way to de-duplicate in Snowflake.

-- 4. Data metric functions (DMFs): measure quality on demand...
SELECT SNOWFLAKE.CORE.NULL_COUNT(SELECT email FROM customers_clean)          AS null_emails,
       SNOWFLAKE.CORE.DUPLICATE_COUNT(SELECT customer_id FROM customers_clean) AS duplicate_ids,
       SNOWFLAKE.CORE.DUPLICATE_COUNT(SELECT email FROM customers_clean)       AS duplicate_emails;

-- ...or attach them to the table and let Snowflake run them on a schedule
ALTER TABLE customers_clean SET DATA_METRIC_SCHEDULE = '5 MINUTE';
ALTER TABLE customers_clean ADD DATA METRIC FUNCTION SNOWFLAKE.CORE.NULL_COUNT ON (email);
ALTER TABLE customers_clean ADD DATA METRIC FUNCTION SNOWFLAKE.CORE.DUPLICATE_COUNT ON (customer_id);
ALTER TABLE customers_clean ADD DATA METRIC FUNCTION SNOWFLAKE.CORE.ROW_COUNT ON ();

-- A custom DMF for a business rule: emails that don't look like emails
CREATE OR REPLACE DATA METRIC FUNCTION invalid_email_count(arg_t TABLE(arg_email VARCHAR))
RETURNS NUMBER
AS
$$
    SELECT COUNT_IF(arg_email IS NOT NULL
                    AND NOT REGEXP_LIKE(arg_email, '^[^@ ]+@[^@ ]+\\.[a-z]{2,}$'))
    FROM arg_t
$$;

SELECT invalid_email_count(SELECT email FROM customers_clean);

ALTER TABLE customers_clean ADD DATA METRIC FUNCTION invalid_email_count ON (email);

SELECT metric_name, ref_entity_name, ref_arguments, schedule, schedule_status
FROM TABLE(INFORMATION_SCHEMA.DATA_METRIC_FUNCTION_REFERENCES(
        REF_ENTITY_NAME => 'citrusmart.lab.customers_clean',
        REF_ENTITY_DOMAIN => 'TABLE'));

-- About 5 to 15 minutes later the scheduled results arrive here:
SELECT measurement_time, metric_name, argument_names, value
FROM SNOWFLAKE.LOCAL.DATA_QUALITY_MONITORING_RESULTS
WHERE table_name = 'CUSTOMERS_CLEAN'
ORDER BY measurement_time DESC;

-- 5. Zero-copy clone: a full, writable copy that shares storage until it changes
CREATE OR REPLACE TABLE customers_clean_test CLONE customers_clean;
UPDATE customers_clean_test SET region = 'Northwest' WHERE region = 'West';
SELECT region, COUNT(*) FROM customers_clean_test GROUP BY region ORDER BY region;
SELECT region, COUNT(*) FROM customers_clean      GROUP BY region ORDER BY region;   -- unchanged

-- 6. Time Travel: undo a mistake
UPDATE customers_clean SET email = NULL;          -- oops: no WHERE clause
SET bad_update = LAST_QUERY_ID();

SELECT COUNT(email) AS emails_now FROM customers_clean;
SELECT COUNT(email) AS emails_before FROM customers_clean BEFORE (STATEMENT => $bad_update);

-- Restore in place: overwrite the table with its own past state. The table
-- object (and the DMFs attached to it) stays the same.
INSERT OVERWRITE INTO customers_clean
SELECT * FROM customers_clean BEFORE (STATEMENT => $bad_update);

SELECT COUNT(email) AS emails_after_restore FROM customers_clean;

-- Another pattern: CREATE TABLE x CLONE customers_clean BEFORE (STATEMENT => ...)
-- gives you the old version side by side for comparison.
-- WHAT TO NOTICE: default Time Travel retention is 1 day; Enterprise Edition
-- allows up to 90 days (DATA_RETENTION_TIME_IN_DAYS).

-- 7. UNDROP
DROP TABLE customers_clean_test;
UNDROP TABLE customers_clean_test;
SHOW TABLES LIKE 'CUSTOMERS_CLEAN%' IN SCHEMA citrusmart.lab;

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: How many raw rows have an email that differs from another row of the
-- SAME customer only by letter case or surrounding spaces?
-- YOUR ANSWER:


-- Exercise 2: Add an EXPECTATION to the NULL_COUNT metric on email so that any
-- value above 50 counts as a failed expectation. (Drop and re-add the DMF with
-- the EXPECTATION clause.)
-- YOUR ANSWER:


-- Exercise 3: Attach SNOWFLAKE.CORE.ACCEPTED_VALUES to CUSTOMERS_CLEAN.REGION so it
-- counts regions that are not North, South, East, West or Central. Then run
-- the same check now with plain SQL.
-- YOUR ANSWER:


-- Exercise 4: Write a query that lists every customer whose signup_date could not
-- be parsed, together with the original raw text from CUSTOMERS_RAW.
-- YOUR ANSWER:


-- Exercise 5: Using Time Travel with AT (OFFSET => -60*5), count the rows of
-- CUSTOMERS_CLEAN_TEST as of five minutes ago. When would this fail?
-- YOUR ANSWER:


-- Exercise 6: Clean up the DMF schedule: suspend all scheduled DMFs on
-- CUSTOMERS_CLEAN.
-- YOUR ANSWER:
