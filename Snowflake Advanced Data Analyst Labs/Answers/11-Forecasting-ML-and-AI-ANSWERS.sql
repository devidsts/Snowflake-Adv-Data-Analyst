/*==============================================================================
 Lab 11 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- Exercise 1
CREATE OR REPLACE VIEW v_region_daily AS
SELECT region, order_date::TIMESTAMP_NTZ AS ts, SUM(revenue)::FLOAT AS revenue
FROM citrusmart.analytics.sales
GROUP BY region, order_date;

CREATE OR REPLACE SNOWFLAKE.ML.FORECAST region_model(
    INPUT_DATA        => TABLE(v_region_daily),
    SERIES_COLNAME    => 'region',
    TIMESTAMP_COLNAME => 'ts',
    TARGET_COLNAME    => 'revenue'
);

CREATE OR REPLACE TABLE region_forecast AS
SELECT * FROM TABLE(region_model!FORECAST(FORECASTING_PERIODS => 14));

SELECT series::STRING AS region, ts::DATE AS day, ROUND(forecast) AS forecast
FROM region_forecast
QUALIFY ROW_NUMBER() OVER (PARTITION BY series ORDER BY ts) <= 3
ORDER BY region, day;
-- A region with no sales on some day simply has no row for that day. The model
-- fills missing time steps itself; a gap-free spine (Lab 07, section 10) makes
-- that choice explicit.

-- Exercise 2
CALL revenue_anomaly!DETECT_ANOMALIES(
    INPUT_DATA        => TABLE(v_anomaly_score),
    TIMESTAMP_COLNAME => 'ts',
    TARGET_COLNAME    => 'revenue',
    CONFIG_OBJECT     => {'prediction_interval': 0.95});
CREATE OR REPLACE TABLE anomalies_95 AS SELECT * FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));

SELECT '0.99' AS setting, COUNT_IF(is_anomaly) AS flagged FROM anomalies_99
UNION ALL
SELECT '0.95', COUNT_IF(is_anomaly) FROM anomalies_95;

SELECT a.ts::DATE AS day, ROUND(a.y) AS actual, ROUND(a.forecast) AS expected
FROM anomalies_95 a
JOIN anomalies_99 b ON b.ts = a.ts
WHERE a.is_anomaly AND NOT b.is_anomaly
ORDER BY day;
-- A narrower interval (0.95) has tighter bounds, so more days fall outside it.

-- Exercise 3
CREATE OR REPLACE VIEW v_churn_features AS
WITH hist AS (
    SELECT o.customer_id,
           COUNT(DISTINCT o.order_id)                                          AS orders_total,
           COUNT(DISTINCT IFF(o.order_date >= '2026-05-03', o.order_id, NULL)) AS orders_last_90d,
           SUM(oi.line_amount) / COUNT(DISTINCT o.order_id)                     AS avg_order_value,
           DATEDIFF(day, MAX(o.order_date), '2026-07-31'::DATE)                 AS days_since_last_order
    FROM citrusmart.analytics.orders o
    JOIN citrusmart.analytics.order_items oi ON oi.order_id = o.order_id
    WHERE o.order_date <= '2026-07-31' AND o.status = 'COMPLETED'
    GROUP BY o.customer_id
),
later AS (
    SELECT DISTINCT customer_id
    FROM citrusmart.analytics.orders
    WHERE order_date BETWEEN '2026-08-01' AND '2026-10-31'
)
SELECT c.customer_id,
       DATEDIFF(day, c.signup_date, '2026-07-31'::DATE) AS tenure_days,
       h.orders_total, h.orders_last_90d,
       ROUND(h.avg_order_value, 2)                     AS avg_order_value,
       h.days_since_last_order,
       c.loyalty_tier, c.segment,
       IFF(l.customer_id IS NULL, 'churned', 'active')  AS status
FROM citrusmart.analytics.customers c
JOIN hist h ON h.customer_id = c.customer_id
LEFT JOIN later l ON l.customer_id = c.customer_id
WHERE c.signup_date < '2026-05-01';

-- Train on 80% (customer_id not divisible by 5); leave customer_id out of the features
CREATE OR REPLACE VIEW v_churn_train AS
SELECT tenure_days, orders_total, orders_last_90d, avg_order_value,
       days_since_last_order, loyalty_tier, segment, status
FROM v_churn_features WHERE MOD(customer_id, 5) <> 0;

CREATE OR REPLACE SNOWFLAKE.ML.CLASSIFICATION churn_model(
    INPUT_DATA     => SYSTEM$REFERENCE('VIEW', 'citrusmart.lab.v_churn_train'),
    TARGET_COLNAME => 'status'
);

CREATE OR REPLACE TABLE churn_predictions AS
SELECT customer_id, status AS actual,
       churn_model!PREDICT(INPUT_DATA => {*}) AS prediction      -- extra columns are ignored
FROM v_churn_features
WHERE MOD(customer_id, 5) = 0;

SELECT COUNT(*) AS customers,
       ROUND(100 * AVG(IFF(prediction:class::STRING = actual, 1, 0)), 1) AS accuracy_pct,
       COUNT_IF(actual = 'churned') AS actual_churned,
       COUNT_IF(prediction:class::STRING = 'churned') AS predicted_churned
FROM churn_predictions;

SELECT customer_id, actual, prediction:class::STRING AS predicted,
       ROUND(prediction:probability:churned::FLOAT, 3) AS p_churn
FROM churn_predictions
ORDER BY p_churn DESC
LIMIT 10;

-- Exercise 4
CALL churn_model!SHOW_EVALUATION_METRICS();
CALL churn_model!SHOW_FEATURE_IMPORTANCE();
-- Expect days_since_last_order and orders_last_90d near the top: members who
-- already stopped ordering are the likeliest to stay away. loyalty_tier also
-- matters (Gold members stay longer).

-- Exercise 5
WITH top3 AS (
    SELECT LISTAGG(ARRAY_TO_STRING(contributor, ', ') || ': change ' || ROUND(contribution)::VARCHAR, '; ')
               WITHIN GROUP (ORDER BY contribution) AS drivers
    FROM (SELECT * FROM october_drivers ORDER BY contribution LIMIT 3)
)
SELECT AI_COMPLETE('llama3.3-70b',
       'In two sentences for a retail executive, explain this month-over-month revenue change. '
       || 'Segments and their contribution in USD: ' || drivers) AS explanation
FROM top3;
