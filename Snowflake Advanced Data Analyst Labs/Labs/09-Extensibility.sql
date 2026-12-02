/*==============================================================================
 Lab 09 · Extending SQL: UDFs, UDTFs, stored procedures and views
 SnowPro Advanced: Data Analyst · Module 5.1
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          25 minutes (12 walkthrough, 13 exercises; finish any extras after class)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 1.7 UDFs · 3.1 UDFs, UDTFs, stored procedures including
                  asynchronous child jobs, regular, secure and materialized views
 Materialized views need Enterprise Edition (trial accounts qualify).
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. SQL scalar UDF: one definition of a business rule
CREATE OR REPLACE FUNCTION margin_pct(revenue NUMBER(12,2), cost NUMBER(12,2))
RETURNS NUMBER(6,2)
AS
$$
    IFF(revenue = 0, NULL, ROUND(100 * (revenue - cost) / revenue, 2))
$$;

SELECT category, margin_pct(SUM(revenue), SUM(cost)) AS margin_pct
FROM citrusmart.analytics.sales
GROUP BY category
ORDER BY margin_pct DESC;

-- 2. Python UDF: logic that is awkward in SQL
CREATE OR REPLACE FUNCTION email_domain(email VARCHAR)
RETURNS VARCHAR
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
HANDLER = 'domain'
AS
$$
def domain(email):
    if email is None or '@' not in email:
        return None
    return email.split('@', 1)[1].strip().lower()
$$;

SELECT email_domain(email) AS domain, COUNT(*) FROM citrusmart.analytics.customers GROUP BY 1;

-- 3. SQL UDTF: a function that returns a table (here, a date spine)
CREATE OR REPLACE FUNCTION date_spine(start_date DATE, end_date DATE)
RETURNS TABLE (spine_date DATE)
AS
$$
    SELECT spine_date
    FROM (SELECT DATEADD(day, SEQ4(), start_date) AS spine_date
          FROM TABLE(GENERATOR(ROWCOUNT => 3660)))      -- up to 10 years
    WHERE spine_date <= end_date
$$;

SELECT d.spine_date, COALESCE(SUM(s.revenue), 0) AS revenue
FROM TABLE(date_spine('2026-09-05'::DATE, '2026-09-10'::DATE)) d
LEFT JOIN citrusmart.analytics.sales s ON s.order_date = d.spine_date AND s.channel = 'Partner' AND s.region = 'North'
GROUP BY d.spine_date
ORDER BY d.spine_date;

-- 4. Stored procedure (Snowflake Scripting): variables, a loop, error handling
CREATE OR REPLACE TABLE monthly_kpis (
    month        DATE,
    region       VARCHAR,
    revenue      NUMBER(14,2),
    orders       NUMBER,
    refreshed_at TIMESTAMP_LTZ
);

CREATE OR REPLACE PROCEDURE refresh_monthly_kpis(months_back NUMBER)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS
$$
DECLARE
    start_month DATE;
    rows_added  NUMBER DEFAULT 0;
    bad_input   EXCEPTION (-20001, 'months_back must be between 1 and 24');
BEGIN
    IF (months_back < 1 OR months_back > 24) THEN
        RAISE bad_input;
    END IF;
    start_month := DATEADD(month, -months_back, '2026-11-01'::DATE);

    DELETE FROM monthly_kpis WHERE month >= :start_month;
    INSERT INTO monthly_kpis
        SELECT order_month, region, SUM(revenue), COUNT(DISTINCT order_id), CURRENT_TIMESTAMP()
        FROM citrusmart.analytics.sales
        WHERE order_month >= :start_month
        GROUP BY order_month, region;
    rows_added := SQLROWCOUNT;

    RETURN 'Refreshed ' || rows_added::VARCHAR || ' rows from ' || start_month::VARCHAR;
EXCEPTION
    WHEN OTHER THEN
        RETURN 'Failed: ' || SQLERRM;
END;
$$;

CALL refresh_monthly_kpis(3);
CALL refresh_monthly_kpis(99);          -- caught by the EXCEPTION block
SELECT * FROM monthly_kpis ORDER BY month, region;

-- 5. Asynchronous child jobs: run independent statements at the same time
CREATE OR REPLACE PROCEDURE rebuild_summaries()
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
BEGIN
    CREATE TABLE IF NOT EXISTS summary_by_region   (region VARCHAR,   revenue NUMBER(14,2));
    CREATE TABLE IF NOT EXISTS summary_by_channel  (channel VARCHAR,  revenue NUMBER(14,2));
    CREATE TABLE IF NOT EXISTS summary_by_category (category VARCHAR, revenue NUMBER(14,2));
    ASYNC (INSERT OVERWRITE INTO summary_by_region
           SELECT region, SUM(revenue) FROM citrusmart.analytics.sales GROUP BY region);
    ASYNC (INSERT OVERWRITE INTO summary_by_channel
           SELECT channel, SUM(revenue) FROM citrusmart.analytics.sales GROUP BY channel);
    ASYNC (INSERT OVERWRITE INTO summary_by_category
           SELECT category, SUM(revenue) FROM citrusmart.analytics.sales GROUP BY category);
    AWAIT ALL;                          -- wait for all three before returning
    RETURN 'Three summaries rebuilt in parallel';
END;
$$;

CALL rebuild_summaries();

-- WHAT TO NOTICE: without ASYNC the three statements run one after another.
-- A child job still running when the procedure ends is cancelled, so AWAIT.

-- 6. Views: regular, secure and materialized
CREATE OR REPLACE VIEW v_region_month AS
SELECT order_month, region, SUM(revenue) AS revenue
FROM citrusmart.analytics.sales
GROUP BY order_month, region;

CREATE OR REPLACE SECURE VIEW sv_region_month AS
SELECT order_month, region, SUM(revenue) AS revenue
FROM citrusmart.analytics.sales
GROUP BY order_month, region;

SHOW VIEWS LIKE '%REGION_MONTH' ->> SELECT "name", "is_secure", "text" FROM $1;
-- WHAT TO NOTICE: the secure view's definition is hidden from non-owners, and
-- the optimizer will not use tricks that could reveal hidden rows.

-- Materialized view: results stored and kept current by Snowflake.
-- One table only: no joins, no window functions, no HAVING.
CREATE OR REPLACE TABLE daily_sales_copy AS SELECT * FROM citrusmart.analytics.sales;

CREATE OR REPLACE MATERIALIZED VIEW mv_daily_category AS
SELECT order_date, category, SUM(revenue) AS revenue, COUNT(*) AS lines
FROM daily_sales_copy
GROUP BY order_date, category;

SELECT category, SUM(revenue)
FROM daily_sales_copy
WHERE order_date >= '2026-10-01'
GROUP BY category;
-- The optimizer may answer this from the materialized view even though the query
-- names the base table; the profile then shows MV_DAILY_CATEGORY being scanned.

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Write a SQL UDF AGE_BAND(birth_year NUMBER) that returns
-- '18-29', '30-44', '45-64' or '65+' as of 2026. Use it to count customers per band.
-- YOUR ANSWER:


-- Exercise 2: Write a SQL UDTF TOP_PRODUCTS(region VARCHAR, n NUMBER) that returns
-- the top n products by revenue for a region (product_name, revenue). Call it for
-- 'West' and 3.
-- YOUR ANSWER:


-- Exercise 3: Change REFRESH_MONTHLY_KPIS so that it also returns how many rows it
-- deleted. (Hint: capture SQLROWCOUNT after the DELETE.)
-- YOUR ANSWER:


-- Exercise 4: In a comment: when would you use EXECUTE AS CALLER instead of the
-- default EXECUTE AS OWNER?
-- YOUR ANSWER:


-- Exercise 5: Try to create a materialized view that joins SALES to CUSTOMERS.
-- What error do you get? What would you use instead?
-- YOUR ANSWER:


-- Exercise 6: Grant another role permission to use MARGIN_PCT. (Use PUBLIC.)
-- What is the exact object signature you must give?
-- YOUR ANSWER:
