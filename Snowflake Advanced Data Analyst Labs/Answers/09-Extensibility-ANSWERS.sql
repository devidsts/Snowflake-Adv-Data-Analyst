/*==============================================================================
 Lab 09 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- Exercise 1
CREATE OR REPLACE FUNCTION age_band(birth_year NUMBER)
RETURNS VARCHAR
AS
$$
    CASE WHEN 2026 - birth_year < 30 THEN '18-29'
         WHEN 2026 - birth_year < 45 THEN '30-44'
         WHEN 2026 - birth_year < 65 THEN '45-64'
         ELSE '65+' END
$$;
SELECT age_band(birth_year) AS band, COUNT(*) FROM citrusmart.analytics.customers GROUP BY band ORDER BY band;

-- Exercise 2
CREATE OR REPLACE FUNCTION top_products(p_region VARCHAR, n NUMBER)
RETURNS TABLE (product_name VARCHAR, revenue NUMBER(14,2))
AS
$$
    SELECT product_name, SUM(revenue) AS revenue
    FROM citrusmart.analytics.sales
    WHERE region = p_region
    GROUP BY product_name
    QUALIFY ROW_NUMBER() OVER (ORDER BY SUM(revenue) DESC) <= n
$$;
SELECT * FROM TABLE(top_products('West', 3)) ORDER BY revenue DESC;

-- Exercise 3
CREATE OR REPLACE PROCEDURE refresh_monthly_kpis(months_back NUMBER)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS
$$
DECLARE
    start_month  DATE;
    rows_deleted NUMBER DEFAULT 0;
    rows_added   NUMBER DEFAULT 0;
    bad_input    EXCEPTION (-20001, 'months_back must be between 1 and 24');
BEGIN
    IF (months_back < 1 OR months_back > 24) THEN
        RAISE bad_input;
    END IF;
    start_month := DATEADD(month, -months_back, '2026-11-01'::DATE);
    DELETE FROM monthly_kpis WHERE month >= :start_month;
    rows_deleted := SQLROWCOUNT;
    INSERT INTO monthly_kpis
        SELECT order_month, region, SUM(revenue), COUNT(DISTINCT order_id), CURRENT_TIMESTAMP()
        FROM citrusmart.analytics.sales
        WHERE order_month >= :start_month
        GROUP BY order_month, region;
    rows_added := SQLROWCOUNT;
    RETURN 'Deleted ' || rows_deleted::VARCHAR || ', added ' || rows_added::VARCHAR;
EXCEPTION
    WHEN OTHER THEN
        RETURN 'Failed: ' || SQLERRM;
END;
$$;
CALL refresh_monthly_kpis(3);

-- Exercise 4
-- OWNER (the default): the procedure runs with the owner's privileges, so callers
-- can do exactly what the procedure allows without holding the underlying
-- privileges themselves. Good for controlled operations.
-- CALLER: the procedure runs with the caller's privileges and session context.
-- Use it for utilities that should only act on what the caller could already
-- access, or that need the caller's session variables and settings.

-- Exercise 5
CREATE OR REPLACE MATERIALIZED VIEW mv_bad AS
SELECT s.order_date, c.segment, SUM(s.revenue) AS revenue
FROM daily_sales_copy s JOIN citrusmart.analytics.customers c ON c.customer_id = s.customer_id
GROUP BY s.order_date, c.segment;
-- Error: materialized views cannot contain joins. Use a dynamic table for a
-- joined, automatically refreshed result (or a regular view if freshness on
-- every query matters more than speed).

-- Exercise 6
GRANT USAGE ON FUNCTION citrusmart.lab.margin_pct(NUMBER, NUMBER) TO ROLE PUBLIC;
-- Functions can be overloaded, so the grant names the argument types.
