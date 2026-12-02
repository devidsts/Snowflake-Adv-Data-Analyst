/*==============================================================================
 Lab 12 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;
USE SECONDARY ROLES NONE;

-- Exercise 1
INSERT INTO region_access VALUES ('ANALYST_NORTH', 'South');
USE ROLE analyst_north;
SELECT region, COUNT(*) FROM citrusmart.lab.sales_secured GROUP BY region;   -- North and South
USE ROLE sysadmin;

-- Exercise 2
SELECT SUM(revenue) AS october_revenue FROM citrusmart.lab.sales_secured WHERE order_month = '2026-10-01';
USE ROLE analyst_north;
SELECT SUM(revenue) AS october_revenue FROM citrusmart.lab.sales_secured WHERE order_month = '2026-10-01';
USE ROLE sysadmin;
-- "The dashboard is correct for your role: a row access policy limits your role to
-- the North (and South) regions, so your total covers only those regions."

-- Exercise 3
ALTER MASKING POLICY mask_email SET BODY ->
    CASE WHEN IS_ROLE_IN_SESSION('SYSADMIN')    THEN val
         WHEN IS_ROLE_IN_SESSION('ANALYST_ALL') THEN REGEXP_REPLACE(val, '^[^@]+', '*****')
         ELSE NULL END;

-- Exercise 4
SELECT DAYOFWEEKISO(order_date) AS weekday_no, DAYNAME(order_date) AS weekday, channel,
       ROUND(SUM(revenue) / COUNT(DISTINCT order_id), 2) AS avg_order_value
FROM citrusmart.analytics.sales
WHERE YEAR(order_date) = 2026
GROUP BY weekday_no, weekday, channel
ORDER BY weekday_no, channel;

-- Exercise 5
-- a) Line chart: a trend over ordered time.
-- b) Bar chart: compare a measure across categories (sorted bars).
-- c) Scatter plot: relationship between two measures per customer.
-- d) Scorecard: one headline number, with the target or change beside it.

-- Exercise 6
USE ROLE useradmin;
DROP ROLE IF EXISTS analyst_north;
DROP ROLE IF EXISTS analyst_all;
USE ROLE sysadmin;
USE SECONDARY ROLES ALL;
