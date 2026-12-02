/*==============================================================================
 Lab 03 · Automating pipelines: streams, tasks, dynamic tables, Snowpipe, alerts
 SnowPro Advanced: Data Analyst · Module 3.2
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          30 minutes (18 walkthrough, 12 exercises)
 Before you start: run Setup/00-Lab-Setup.sql (it grants EXECUTE TASK,
                 EXECUTE MANAGED TASK and EXECUTE ALERT to SYSADMIN).
 Exam objectives: 1.5 automate pipelines and scheduling, respond to failures
                  (logging, monitoring, lineage) · 1.6 load from internal stages
 COST NOTE: section 8 suspends everything this lab starts. Run it at the end.
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. A source table that keeps receiving orders, and a summary to keep current
CREATE OR REPLACE TABLE orders_feed (
    order_id      NUMBER(8),
    order_ts      TIMESTAMP_NTZ,
    order_date    DATE,
    customer_id   NUMBER(6),
    channel       VARCHAR(8),
    status        VARCHAR(10)
);

INSERT INTO orders_feed
SELECT order_id, order_ts, order_date, customer_id, channel, status
FROM citrusmart.analytics.orders
WHERE order_date BETWEEN '2026-10-01' AND '2026-10-10';

CREATE OR REPLACE TABLE channel_daily (
    order_date    DATE,
    channel       VARCHAR(8),
    orders        NUMBER
);

-- 2. A stream records changes (CDC) to the table from the moment it is created
CREATE OR REPLACE STREAM orders_feed_stream ON TABLE orders_feed
    SHOW_INITIAL_ROWS = TRUE;           -- also return the rows already in the table, once

SELECT METADATA$ACTION, METADATA$ISUPDATE, COUNT(*)
FROM orders_feed_stream
GROUP BY 1, 2;

-- WHAT TO NOTICE: a SELECT does not move the stream's offset. Run it twice and
-- you get the same rows. Only a DML statement that reads the stream consumes it.

-- 3. Consume the stream with MERGE (one transaction moves the offset)
MERGE INTO channel_daily t
USING (
    SELECT order_date, channel, COUNT(*) AS n
    FROM orders_feed_stream
    WHERE METADATA$ACTION = 'INSERT'
    GROUP BY order_date, channel
) s
ON t.order_date = s.order_date AND t.channel = s.channel
WHEN MATCHED THEN UPDATE SET t.orders = t.orders + s.n
WHEN NOT MATCHED THEN INSERT (order_date, channel, orders) VALUES (s.order_date, s.channel, s.n);

SELECT COUNT(*) AS rows_left_in_stream FROM orders_feed_stream;   -- 0: consumed

-- 4. A serverless task runs that MERGE on a schedule, only when there is new data
CREATE OR REPLACE TASK refresh_channel_daily
    SCHEDULE = '5 MINUTE'
    USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'      -- no WAREHOUSE clause = serverless
    WHEN SYSTEM$STREAM_HAS_DATA('orders_feed_stream')
AS
MERGE INTO channel_daily t
USING (
    SELECT order_date, channel, COUNT(*) AS n
    FROM orders_feed_stream
    WHERE METADATA$ACTION = 'INSERT'
    GROUP BY order_date, channel
) s
ON t.order_date = s.order_date AND t.channel = s.channel
WHEN MATCHED THEN UPDATE SET t.orders = t.orders + s.n
WHEN NOT MATCHED THEN INSERT (order_date, channel, orders) VALUES (s.order_date, s.channel, s.n);

-- Tasks are created suspended. RESUME schedules it; EXECUTE TASK runs it once now.
ALTER TASK refresh_channel_daily RESUME;

INSERT INTO orders_feed
SELECT order_id, order_ts, order_date, customer_id, channel, status
FROM citrusmart.analytics.orders
WHERE order_date BETWEEN '2026-10-11' AND '2026-10-20';

EXECUTE TASK refresh_channel_daily;

-- Wait about a minute, then check what ran:
SELECT name, state, scheduled_time, completed_time, error_message
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'REFRESH_CHANNEL_DAILY'))
ORDER BY scheduled_time DESC
LIMIT 5;

-- WHAT TO NOTICE: when the stream is empty, the WHEN condition is false and the
-- run is SKIPPED. The check runs in cloud services without a warehouse; a
-- skipped run incurs only a nominal charge.

-- 5. A dynamic table: describe the result, Snowflake keeps it fresh
CREATE OR REPLACE DYNAMIC TABLE channel_daily_dt
    TARGET_LAG = '1 day'                -- how stale the result may get
    WAREHOUSE = analyst_wh
AS
SELECT order_date, channel, COUNT(*) AS orders
FROM orders_feed
GROUP BY order_date, channel;

ALTER DYNAMIC TABLE channel_daily_dt REFRESH;    -- refresh now instead of waiting

SELECT * FROM channel_daily_dt ORDER BY order_date, channel LIMIT 10;

-- Streams + tasks: you write the change logic (imperative). Dynamic tables:
-- you write the query; Snowflake works out what changed and refreshes on its
-- schedule (declarative). Both run in batches on a schedule.

-- 6. Snowpipe on an internal stage: continuous loading without a warehouse
CREATE OR REPLACE STAGE lab03_stage;

CREATE OR REPLACE PIPE orders_pipe
AS
COPY INTO orders_feed
FROM @lab03_stage
FILE_FORMAT = (TYPE = CSV SKIP_HEADER = 1);

-- Drop a new file on the stage (here by unloading 10 days of orders to it)
COPY INTO @lab03_stage/batch_2026_10_21.csv
FROM (SELECT order_id, order_ts, order_date, customer_id, channel, status
      FROM citrusmart.analytics.orders
      WHERE order_date BETWEEN '2026-10-21' AND '2026-10-31')
FILE_FORMAT = (TYPE = CSV COMPRESSION = NONE)
HEADER = TRUE SINGLE = TRUE OVERWRITE = TRUE;

-- Internal stages have no cloud event notifications, so tell the pipe to look:
ALTER PIPE orders_pipe REFRESH;

SELECT SYSTEM$PIPE_STATUS('orders_pipe');

-- After 30 to 60 seconds:
SELECT file_name, pipe_name, row_count, status, last_load_time
FROM TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
        TABLE_NAME => 'ORDERS_FEED',
        START_TIME => DATEADD(hour, -1, CURRENT_TIMESTAMP())));

-- WHAT TO NOTICE: on external stages AUTO_INGEST = TRUE plus cloud event
-- notifications trigger the pipe instead of REFRESH. Snowpipe bills a fixed
-- number of credits per GB loaded in every edition (no per-file charge), and
-- no warehouse is needed.

-- 7. An alert watches the data and acts when a condition is true
CREATE OR REPLACE TABLE alert_log (
    alert_time    TIMESTAMP_LTZ,
    message       VARCHAR
);

CREATE OR REPLACE ALERT cancellations_spike
    WAREHOUSE = analyst_wh
    SCHEDULE = '60 MINUTE'
    IF (EXISTS (
        SELECT 1 FROM orders_feed
        WHERE status = 'CANCELLED'
        GROUP BY order_date
        HAVING COUNT(*) > 5))
    THEN
        INSERT INTO alert_log VALUES (CURRENT_TIMESTAMP(), 'More than 5 cancellations on a day');

EXECUTE ALERT cancellations_spike;      -- run the check once now

SELECT name, state, scheduled_time, condition_query_id
FROM TABLE(INFORMATION_SCHEMA.ALERT_HISTORY(SCHEDULED_TIME_RANGE_START => DATEADD(hour, -1, CURRENT_TIMESTAMP())))
ORDER BY scheduled_time DESC;

SELECT * FROM alert_log;

-- An alert action can also send email with SYSTEM$SEND_EMAIL, which needs a
-- notification integration created by an administrator.

-- 8. Clean up: stop everything that runs on a schedule
ALTER TASK  refresh_channel_daily SUSPEND;
ALTER ALERT cancellations_spike   SUSPEND;
ALTER DYNAMIC TABLE channel_daily_dt SUSPEND;
ALTER PIPE  orders_pipe SET PIPE_EXECUTION_PAUSED = TRUE;

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Insert three new orders into ORDERS_FEED, then query the stream.
-- What are METADATA$ACTION and METADATA$ISUPDATE for those rows? Then UPDATE one
-- of them and query the stream again. How does an update appear?
-- YOUR ANSWER:


-- Exercise 2: Create a stream ORDERS_FEED_APPEND on ORDERS_FEED with
-- APPEND_ONLY = TRUE. Repeat Exercise 1 with an INSERT and a DELETE. Which
-- changes does an append-only stream record?
-- YOUR ANSWER:


-- Exercise 3: Create a serverless task WEEKLY_SUMMARY that runs every Monday at
-- 06:00 America/New_York and rebuilds a table CHANNEL_WEEKLY from ORDERS_FEED.
-- Leave it suspended. Then use SHOW TASKS to check its schedule and state.
-- YOUR ANSWER:


-- Exercise 4: Find every task run in the last hour that FAILED, with its error
-- message. (If none failed, the query returns no rows; that is fine.)
-- YOUR ANSWER:


-- Exercise 5: In a comment, give one situation where you would choose a dynamic
-- table over a stream and task, and one where you would not.
-- YOUR ANSWER:


-- Exercise 6 (lineage and auditing): Using SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY,
-- list the objects modified by your queries in the last day. ACCOUNT_USAGE
-- views can lag by up to three hours, so this may return nothing yet.
-- In Snowsight, also open Catalog » Explorer » CITRUSMART » LAB »
-- CHANNEL_DAILY_DT and look at its Lineage tab.
-- YOUR ANSWER:


/* OPTIONAL · External tables (needs your own cloud storage; not run in class)
   An external table reads files that stay in S3, Azure or GCS:

   CREATE STAGE ext_stage URL = 's3://your-bucket/orders/' STORAGE_INTEGRATION = your_integration;
   CREATE EXTERNAL TABLE orders_ext (
       order_date DATE AS (VALUE:c3::DATE),
       channel    VARCHAR AS (VALUE:c5::VARCHAR)
   )
   PARTITION BY (order_date)
   LOCATION = @ext_stage
   FILE_FORMAT = (TYPE = CSV SKIP_HEADER = 1)
   AUTO_REFRESH = FALSE;
   ALTER EXTERNAL TABLE orders_ext REFRESH;          -- register new files

   Columns are expressions over the VALUE variant; partition columns let
   queries skip files.
*/
