/*==============================================================================
 Lab 11 · Forecasting, ML functions and Cortex AI functions
 SnowPro Advanced: Data Analyst · Module 5.3
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          35 minutes (20 walkthrough, 15 exercises)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 1.7 ML functions (classification, top insights, anomaly
                  detection) and AI functions · 3.3 causes of anomalies ·
                  3.4 forecasting with statistics and built-in functions
 COST NOTE: training ML models uses your warehouse for a minute or two each.
 AI functions bill per token; section 6 limits the rows it sends.
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Prepare the series: TIMESTAMP_NTZ time column, numeric target, no gaps.
--    Hold out the last 30 days so we can test the forecast honestly.
CREATE OR REPLACE VIEW v_revenue_train AS
SELECT series_date::TIMESTAMP_NTZ AS ts, revenue::FLOAT AS revenue
FROM citrusmart.analytics.daily_revenue
WHERE series_date <= '2026-10-01';

CREATE OR REPLACE VIEW v_revenue_holdout AS
SELECT series_date::TIMESTAMP_NTZ AS ts, revenue::FLOAT AS revenue
FROM citrusmart.analytics.daily_revenue
WHERE series_date > '2026-10-01';                       -- 2026-10-02 .. 2026-10-31

-- 2. Train a forecasting model and forecast the 30 held-out days
CREATE OR REPLACE SNOWFLAKE.ML.FORECAST revenue_model(
    INPUT_DATA        => TABLE(v_revenue_train),
    TIMESTAMP_COLNAME => 'ts',
    TARGET_COLNAME    => 'revenue'
);

CREATE OR REPLACE TABLE revenue_forecast AS
SELECT * FROM TABLE(revenue_model!FORECAST(
    FORECASTING_PERIODS => 30,
    CONFIG_OBJECT       => {'prediction_interval': 0.9}));

SELECT ts, ROUND(forecast) AS forecast, ROUND(lower_bound) AS lower_90, ROUND(upper_bound) AS upper_90
FROM revenue_forecast ORDER BY ts LIMIT 10;

-- The model's own cross-validation metrics:
CALL revenue_model!SHOW_EVALUATION_METRICS();

-- 3. Is it better than a simple rule? Compare with a seasonal naive baseline:
--    "same weekday in the last week before the cut-off".
WITH scored AS (
    SELECT h.ts, h.revenue AS actual, f.forecast,
           b.revenue AS naive,
           f.lower_bound, f.upper_bound
    FROM v_revenue_holdout h
    JOIN revenue_forecast f ON f.ts = h.ts
    JOIN v_revenue_train  b ON b.ts = DATEADD(day, -7 * CEIL(DATEDIFF(day, '2026-10-01', h.ts) / 7), h.ts)
)
SELECT ROUND(AVG(ABS(actual - forecast)), 0)                 AS mae_model,
       ROUND(AVG(ABS(actual - naive)), 0)                    AS mae_naive,
       ROUND(100 * AVG(ABS(actual - forecast) / actual), 1)  AS mape_model_pct,
       ROUND(100 * AVG(ABS(actual - naive) / actual), 1)     AS mape_naive_pct,
       ROUND(SQRT(AVG(POWER(actual - forecast, 2))), 0)      AS rmse_model,
       ROUND(100 * AVG(IFF(actual BETWEEN lower_bound AND upper_bound, 1, 0)), 0) AS pct_inside_90_interval
FROM scored;

-- WHAT TO NOTICE: a model earns its place only if it beats the baseline on data
-- it never saw. The interval coverage should be near 90%.

-- 4. Anomaly detection: learn "normal" from history, then score Aug-Oct 2026
CREATE OR REPLACE VIEW v_anomaly_train AS
SELECT series_date::TIMESTAMP_NTZ AS ts, revenue::FLOAT AS revenue
FROM citrusmart.analytics.daily_revenue
WHERE series_date < '2026-08-01';

CREATE OR REPLACE VIEW v_anomaly_score AS
SELECT series_date::TIMESTAMP_NTZ AS ts, revenue::FLOAT AS revenue
FROM citrusmart.analytics.daily_revenue
WHERE series_date >= '2026-08-01';

CREATE OR REPLACE SNOWFLAKE.ML.ANOMALY_DETECTION revenue_anomaly(
    INPUT_DATA        => TABLE(v_anomaly_train),
    TIMESTAMP_COLNAME => 'ts',
    TARGET_COLNAME    => 'revenue',
    LABEL_COLNAME     => ''                       -- no labelled anomalies: unsupervised
);

CALL revenue_anomaly!DETECT_ANOMALIES(
    INPUT_DATA        => TABLE(v_anomaly_score),
    TIMESTAMP_COLNAME => 'ts',
    TARGET_COLNAME    => 'revenue',
    CONFIG_OBJECT     => {'prediction_interval': 0.99});

CREATE OR REPLACE TABLE anomalies_99 AS SELECT * FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));

SELECT ts::DATE AS day, ROUND(y) AS actual, ROUND(forecast) AS expected,
       ROUND(lower_bound) AS low, ROUND(upper_bound) AS high, ROUND(distance, 2) AS distance
FROM anomalies_99
WHERE is_anomaly
ORDER BY ts;

-- WHAT TO NOTICE: the planted payment outage (2026-09-08) and the bulk catering
-- day (2026-09-21) should both be flagged. prediction_interval is the
-- sensitivity dial: 0.99 (the default) flags fewer days than 0.95.

-- 5. Top Insights: which segments explain the October drop?
CREATE OR REPLACE VIEW v_insights_input AS
SELECT region, channel, category, loyalty_tier,          -- every other column is a dimension
       revenue::FLOAT                AS revenue,         -- the metric
       order_month = '2026-10-01'   AS label            -- TRUE = test period, FALSE = control
FROM citrusmart.analytics.sales
WHERE order_month IN ('2026-09-01', '2026-10-01');

CREATE OR REPLACE SNOWFLAKE.ML.TOP_INSIGHTS insights();

CALL insights!GET_DRIVERS(
    INPUT_DATA     => TABLE(v_insights_input),
    LABEL_COLNAME  => 'label',
    METRIC_COLNAME => 'revenue');

CREATE OR REPLACE TABLE october_drivers AS SELECT * FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));

SELECT contributor, ROUND(metric_control) AS sep, ROUND(metric_test) AS oct,
       ROUND(contribution) AS contribution, ROUND(relative_contribution, 3) AS share_of_change,
       ROUND(growth_rate, 3) AS growth_rate
FROM october_drivers
ORDER BY contribution
LIMIT 10;

-- WHAT TO NOTICE: the first row is the overall change; the segments below it
-- rank how much each explains. Expect region = West with channel = Mobile near
-- the top: Top Insights searches combinations you might not think to try.

-- 6. Cortex AI functions on review text (keep the row count small: billed per token)
SELECT review_id, rating, review_text,
       FILTER(AI_SENTIMENT(review_text):categories,              -- pick the 'overall' record;
              c -> c:name::STRING = 'overall')[0]:sentiment::STRING   -- its position isn't guaranteed
                                                                AS overall_sentiment,
       AI_CLASSIFY(review_text,
                   ['delivery', 'price', 'packaging', 'store staff', 'mobile app', 'quality', 'availability']):labels[0]::STRING AS topic
FROM citrusmart.analytics.product_reviews
ORDER BY review_id
LIMIT 20;

-- AI_FILTER in a WHERE clause: a yes/no question per row
SELECT COUNT(*) AS app_complaints
FROM (SELECT review_text FROM citrusmart.analytics.product_reviews ORDER BY review_id LIMIT 50)
WHERE AI_FILTER(PROMPT('Does this review complain about the mobile app? {0}', review_text));

-- AI_AGG summarizes many rows into one answer per group
SELECT p.category,
       AI_AGG(r.review_text, 'Summarize the main complaints in two short sentences for a store manager.') AS summary
FROM (SELECT * FROM citrusmart.analytics.product_reviews ORDER BY review_id LIMIT 120) r
JOIN citrusmart.analytics.products p ON p.product_id = r.product_id
GROUP BY p.category;

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Train a multi-series model REGION_MODEL that forecasts daily revenue
-- per region (series column = region) for the next 14 days after 2026-10-31.
-- Build the input view from CITRUSMART.ANALYTICS.SALES. Save the forecast to a
-- table and show the first 3 days for each region.
-- YOUR ANSWER:


-- Exercise 2: Rerun DETECT_ANOMALIES at prediction_interval 0.95 and save it as
-- ANOMALIES_95. How many days does each setting flag? Which days are flagged at
-- 0.95 but not 0.99?
-- YOUR ANSWER:


-- Exercise 3: Churn classification. Build a training view of members who signed
-- up before 2026-05-01 and ordered before 2026-08-01, with features computed
-- only from orders up to 2026-07-31 (tenure_days, orders_total, orders_last_90d,
-- avg_order_value, days_since_last_order, loyalty_tier, segment) and a target
-- column STATUS = 'churned' if they placed no order from 2026-08-01 to 2026-10-31,
-- else 'active'. Train CHURN_MODEL on customers whose id is not divisible by 5,
-- then predict for the rest. Report accuracy on those held-out customers.
-- YOUR ANSWER:


-- Exercise 4: Show the evaluation metrics and the feature importance of CHURN_MODEL.
-- Which feature matters most? Does that make business sense?
-- YOUR ANSWER:


-- Exercise 5: Use AI_COMPLETE to write a two-sentence explanation of the October
-- drop for an executive, passing in the top three rows of OCTOBER_DRIVERS as
-- text. (If the model is not available in your region, try another model name
-- or ask your instructor about cross-region inference.)
-- YOUR ANSWER:
