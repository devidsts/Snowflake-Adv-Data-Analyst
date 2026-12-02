/*==============================================================================
 Lab 12 · Reporting layer, governance and dashboards
 SnowPro Advanced: Data Analyst · Module 6
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          25 minutes (12 walkthrough, 13 exercises; finish any extras after class)
 Before you start: run Setup/00-Lab-Setup.sql (it grants APPLY MASKING POLICY
                 and APPLY ROW ACCESS POLICY to SYSADMIN).
 Exam objectives: 4.1 set context, naming conventions, effects of row access
                  policies and dynamic data masking, chart types, BI tool
                  connections, dashboards and filters · 4.2 automate and
                  operationalize, share dashboards · 4.3 present and
                  troubleshoot reports
 Masking and row access policies need Enterprise Edition (trial accounts qualify).
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. A reporting layer: one documented view per business question,
--    business-friendly names, one grain, stable column order
CREATE OR REPLACE VIEW rpt_daily_sales
    COMMENT = 'Completed sales by day, region, channel and category. Grain: one row per day x region x channel x category.'
AS
SELECT order_date                         AS "Order Date",
       region                             AS "Region",
       channel                            AS "Channel",
       category                           AS "Category",
       COUNT(DISTINCT order_id)           AS "Orders",
       SUM(quantity)                      AS "Units",
       ROUND(SUM(revenue), 2)             AS "Revenue USD",
       ROUND(SUM(revenue - cost), 2)      AS "Gross Margin USD"
FROM citrusmart.analytics.sales
GROUP BY order_date, region, channel, category;

SELECT * FROM rpt_daily_sales WHERE "Order Date" = '2026-10-15' ORDER BY "Revenue USD" DESC LIMIT 10;

-- WHAT TO NOTICE: quoted aliases keep spaces and case for BI tools and
-- dashboards, but then every query must quote them. Many teams prefer
-- REVENUE_USD-style names and set display names in the BI tool instead.

-- 2. Roles to test with. Creating roles is USERADMIN's job, not SYSADMIN's.
USE ROLE useradmin;
CREATE ROLE IF NOT EXISTS analyst_north   COMMENT = 'Sees North region only (Lab 12)';
CREATE ROLE IF NOT EXISTS analyst_all     COMMENT = 'Sees every region, email masked (Lab 12)';
GRANT ROLE analyst_north TO ROLE sysadmin;        -- keep the role hierarchy tidy
GRANT ROLE analyst_all   TO ROLE sysadmin;
SET me = CURRENT_USER();
GRANT ROLE analyst_north TO USER IDENTIFIER($me);
GRANT ROLE analyst_all   TO USER IDENTIFIER($me);

USE ROLE sysadmin;
GRANT USAGE ON WAREHOUSE analyst_wh TO ROLE analyst_north;
GRANT USAGE ON WAREHOUSE analyst_wh TO ROLE analyst_all;
GRANT USAGE ON DATABASE citrusmart TO ROLE analyst_north;
GRANT USAGE ON DATABASE citrusmart TO ROLE analyst_all;
GRANT USAGE ON SCHEMA citrusmart.lab TO ROLE analyst_north;
GRANT USAGE ON SCHEMA citrusmart.lab TO ROLE analyst_all;

-- 3. Row access policy: each row is visible only to roles mapped to its region
CREATE OR REPLACE TABLE region_access (role_name VARCHAR, region VARCHAR);
INSERT INTO region_access VALUES ('ANALYST_NORTH', 'North');

CREATE OR REPLACE ROW ACCESS POLICY rap_region
AS (row_region VARCHAR) RETURNS BOOLEAN ->
    IS_ROLE_IN_SESSION('SYSADMIN')
    OR IS_ROLE_IN_SESSION('ANALYST_ALL')
    OR EXISTS (SELECT 1 FROM region_access m
               WHERE m.region = row_region           -- argument named row_region, so it
                 AND m.role_name = CURRENT_ROLE());  -- can't be confused with m.region

-- The policy goes on a table; the reporting copy here keeps the shared data untouched
CREATE OR REPLACE TABLE sales_secured AS
SELECT s.*, c.email
FROM citrusmart.analytics.sales s
JOIN citrusmart.analytics.customers c ON c.customer_id = s.customer_id;

ALTER TABLE sales_secured ADD ROW ACCESS POLICY rap_region ON (region);

-- 4. Dynamic data masking: email visible only to SYSADMIN
CREATE OR REPLACE MASKING POLICY mask_email AS (val VARCHAR) RETURNS VARCHAR ->
    CASE WHEN IS_ROLE_IN_SESSION('SYSADMIN') THEN val
         ELSE REGEXP_REPLACE(val, '^[^@]+', '*****') END;

ALTER TABLE sales_secured MODIFY COLUMN email SET MASKING POLICY mask_email;

GRANT SELECT ON TABLE sales_secured TO ROLE analyst_north;
GRANT SELECT ON TABLE sales_secured TO ROLE analyst_all;

-- 5. Test as each role. Secondary roles would mix in your other roles' access,
--    so turn them off while testing.
USE SECONDARY ROLES NONE;

USE ROLE analyst_north;
SELECT region, COUNT(*) AS lines, ANY_VALUE(email) AS sample_email FROM citrusmart.lab.sales_secured GROUP BY region;

USE ROLE analyst_all;
SELECT region, COUNT(*) AS lines, ANY_VALUE(email) AS sample_email FROM citrusmart.lab.sales_secured GROUP BY region;

USE ROLE sysadmin;
SELECT region, COUNT(*) AS lines, ANY_VALUE(email) AS sample_email FROM citrusmart.lab.sales_secured GROUP BY region;

-- WHAT TO NOTICE: same table, same query, three different answers. A dashboard
-- that "shows the wrong total" is often a role question: report totals depend on
-- the viewer's row access, and masked columns change what can be grouped or joined.

-- 6. Chart-ready queries (one row per point; clear names; sorted)
-- Line chart: trend over time
SELECT DATE_TRUNC('week', "Order Date") AS week, SUM("Revenue USD") AS revenue
FROM rpt_daily_sales GROUP BY week ORDER BY week;

-- Bar chart: compare categories
SELECT "Category", SUM("Revenue USD") AS revenue
FROM rpt_daily_sales WHERE "Order Date" >= '2026-10-01' GROUP BY 1 ORDER BY revenue DESC;

-- Heatgrid: two dimensions and one measure
SELECT DAYNAME("Order Date") AS weekday, "Region", SUM("Orders") AS orders
FROM rpt_daily_sales GROUP BY 1, 2;

-- Scatter: two measures per entity
SELECT customer_id, COUNT(DISTINCT order_id) AS orders, SUM(revenue) AS revenue
FROM citrusmart.analytics.sales GROUP BY customer_id;

-- Scorecard: one number (plus a comparison)
SELECT SUM(IFF(order_month = '2026-10-01', revenue, 0)) AS october_revenue,
       SUM(IFF(order_month = '2026-09-01', revenue, 0)) AS september_revenue
FROM citrusmart.analytics.sales;

-- 7. Build a dashboard (Snowsight, preview feature)
--    a) Projects » Workspaces » Create » Dashboard. Name it "CitrusMart Sales".
--    b) Add a filter named region (values from a query:
--       SELECT DISTINCT "Region" FROM citrusmart.lab.rpt_daily_sales).
--    c) Add a chart tile with this SQL and choose Line:
--         SELECT DATE_TRUNC('week', "Order Date") AS week, SUM("Revenue USD") AS revenue
--         FROM citrusmart.lab.rpt_daily_sales
--         WHERE "Region" = {{ filter('region') }}
--         GROUP BY week ORDER BY week
--    d) Add a scorecard tile and a markdown tile that states the metric definition.
--    e) Share it: create the dashboard artifact and choose who can open it.
--       Viewers' tile queries run with THEIR roles (row access applies).

-- 8. Operationalize: refresh a summary every morning, and record the refresh
CREATE OR REPLACE TABLE rpt_region_month AS
SELECT order_month, region, SUM(revenue) AS revenue
FROM citrusmart.analytics.sales GROUP BY order_month, region;

CREATE OR REPLACE TASK refresh_rpt_region_month
    SCHEDULE = 'USING CRON 30 6 * * * UTC'
    USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'
AS
INSERT OVERWRITE INTO rpt_region_month
SELECT order_month, region, SUM(revenue) FROM citrusmart.analytics.sales GROUP BY order_month, region;
-- (left suspended; ALTER TASK refresh_rpt_region_month RESUME; would schedule it)

-- 9. Hand a file to someone outside Snowflake: unload a report to a stage
CREATE OR REPLACE STAGE report_exports;
COPY INTO @report_exports/region_month.csv
FROM (SELECT * FROM rpt_region_month ORDER BY order_month, region)
FILE_FORMAT = (TYPE = CSV COMPRESSION = NONE FIELD_OPTIONALLY_ENCLOSED_BY = '"')
HEADER = TRUE SINGLE = TRUE OVERWRITE = TRUE;
LIST @report_exports;
-- Recipients download it from the stage (in Snowsight, open the stage under
-- Catalog » Explorer » CITRUSMART » LAB » Stages) or with GET from Snowflake CLI.

-- 10. Connecting BI tools: what they need
SELECT CURRENT_ORGANIZATION_NAME() || '-' || CURRENT_ACCOUNT_NAME() AS account_identifier,
       CURRENT_REGION() AS region, CURRENT_ROLE() AS role, CURRENT_WAREHOUSE() AS warehouse;
-- Server: <account_identifier>.snowflakecomputing.com, plus a warehouse, a role,
-- and an authentication method (SSO, OAuth or key pair; password-only sign-in
-- is being phased out). Live/DirectQuery connections run SQL on every
-- interaction and cost warehouse credits; extracts/imports run at refresh.

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Give ANALYST_NORTH access to the South region as well, using only
-- the mapping table (no change to the policy). Verify as ANALYST_NORTH.
-- YOUR ANSWER:


-- Exercise 2: A manager says the dashboard total for October is "wrong": they see
-- less revenue than you. Write the two queries (as SYSADMIN and as ANALYST_NORTH)
-- that explain why, and the sentence you would send back.
-- YOUR ANSWER:


-- Exercise 3: Change MASK_EMAIL so that ANALYST_ALL sees only the domain part
-- (for example *****@example.com) and every other role sees NULL. (A masking
-- policy can be replaced only after it is unset, or use ALTER MASKING POLICY.)
-- YOUR ANSWER:


-- Exercise 4: Write the chart-ready query for a heatgrid of average order value
-- by weekday (rows) and channel (columns) for 2026, sorted Monday to Sunday.
-- YOUR ANSWER:


-- Exercise 5: Which chart would you choose for each question, and why?
--   a) Is revenue growing month over month?  b) Which region sells most Frozen?
--   c) Do customers with more orders spend more per order?
--   d) What was October revenue versus target?
-- YOUR ANSWER:


-- Exercise 6: Clean up: drop the roles ANALYST_NORTH and ANALYST_ALL (as USERADMIN)
-- and turn secondary roles back on with USE SECONDARY ROLES ALL.
-- YOUR ANSWER:
