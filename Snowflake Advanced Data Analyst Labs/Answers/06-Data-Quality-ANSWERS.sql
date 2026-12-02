/*==============================================================================
 Lab 06 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- Exercise 1
SELECT COUNT(*) AS rows_differing_only_by_case_or_space
FROM citrusmart.raw.customers_raw a
JOIN citrusmart.raw.customers_raw b
  ON a.customer_id = b.customer_id
 AND a.email <> b.email
 AND LOWER(TRIM(a.email)) = LOWER(TRIM(b.email));
-- Each duplicated pair is counted from both sides (2 x 60 = 120, minus any pair
-- where the email is NULL).

-- Exercise 2
ALTER TABLE customers_clean DROP DATA METRIC FUNCTION SNOWFLAKE.CORE.NULL_COUNT ON (email);
ALTER TABLE customers_clean ADD DATA METRIC FUNCTION SNOWFLAKE.CORE.NULL_COUNT ON (email)
    EXPECTATION email_nulls_under_50 (VALUE <= 50);

-- Exercise 3
-- Attach the system DMF; the lambda says what an ACCEPTED value looks like, and
-- the metric counts the rows that are NOT accepted.
ALTER TABLE customers_clean ADD DATA METRIC FUNCTION SNOWFLAKE.CORE.ACCEPTED_VALUES
    ON (region, region -> region IN ('North', 'South', 'East', 'West', 'Central'));
-- Results arrive with the next scheduled run. Same check right now in plain SQL:
SELECT COUNT_IF(region NOT IN ('North', 'South', 'East', 'West', 'Central') OR region IS NULL) AS bad_regions
FROM customers_clean;                    -- 0 after cleaning

-- Exercise 4
SELECT c.customer_id, r.signup_date AS raw_text
FROM customers_clean c
JOIN citrusmart.raw.customers_raw r ON TO_NUMBER(r.customer_id) = c.customer_id
WHERE c.signup_date IS NULL;

-- Exercise 5
SELECT COUNT(*) FROM customers_clean_test AT (OFFSET => -60*5);
-- Fails with "Time travel data is not available" if the table did not exist
-- five minutes ago (it was created during this lab), or if the offset is
-- older than the retention period.

-- Exercise 6
ALTER TABLE customers_clean SET DATA_METRIC_SCHEDULE = '';
