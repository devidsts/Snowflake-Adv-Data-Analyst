/*==============================================================================
 Lab 03 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- Exercise 1
INSERT INTO orders_feed VALUES
    (400001, '2026-11-01 09:00:00', '2026-11-01', 10, 'Web',    'COMPLETED'),
    (400002, '2026-11-01 09:05:00', '2026-11-01', 11, 'Store',  'COMPLETED'),
    (400003, '2026-11-01 09:10:00', '2026-11-01', 12, 'Mobile', 'COMPLETED');
SELECT order_id, METADATA$ACTION, METADATA$ISUPDATE FROM orders_feed_stream;
-- INSERT, FALSE for all three.
UPDATE orders_feed SET status = 'CANCELLED' WHERE order_id = 400001;
SELECT order_id, status, METADATA$ACTION, METADATA$ISUPDATE FROM orders_feed_stream;
-- 400001 was inserted and then updated after the stream's offset, so the stream
-- shows the net change: one INSERT row with the new value. For a row that
-- existed before the offset, an UPDATE appears as a DELETE + INSERT pair with
-- METADATA$ISUPDATE = TRUE.

-- Exercise 2
CREATE OR REPLACE STREAM orders_feed_append ON TABLE orders_feed APPEND_ONLY = TRUE;
INSERT INTO orders_feed VALUES (400004, '2026-11-01 10:00:00', '2026-11-01', 13, 'Web', 'COMPLETED');
DELETE FROM orders_feed WHERE order_id = 400002;
SELECT order_id, METADATA$ACTION FROM orders_feed_append;
-- Only the insert (400004). Append-only streams record inserts and ignore
-- updates and deletes, which makes them cheaper for insert-only feeds.

-- Exercise 3
CREATE OR REPLACE TASK weekly_summary
    SCHEDULE = 'USING CRON 0 6 * * MON America/New_York'
    USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'
AS
CREATE OR REPLACE TABLE channel_weekly AS
SELECT DATE_TRUNC('week', order_date) AS week_start, channel, COUNT(*) AS orders
FROM orders_feed
GROUP BY week_start, channel;

SHOW TASKS LIKE 'WEEKLY_SUMMARY'
    ->> SELECT "name", "schedule", "state", "warehouse" FROM $1;
-- state = suspended until ALTER TASK weekly_summary RESUME.

-- Exercise 4
SELECT name, scheduled_time, error_code, error_message
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
        SCHEDULED_TIME_RANGE_START => DATEADD(hour, -1, CURRENT_TIMESTAMP()),
        ERROR_ONLY => TRUE))
ORDER BY scheduled_time DESC;

-- Exercise 5
-- Choose a dynamic table when the result is a query over other tables and you
-- want Snowflake to work out the incremental changes and the schedule from a
-- target lag (for example, a daily summary or a joined reporting table).
-- Choose a stream and task when you need procedural control: calling a stored
-- procedure, sending notifications, writing to several targets, or running
-- logic a dynamic table query cannot express.

-- Exercise 6
SELECT ah.query_start_time,
       ah.user_name,
       om.value:objectName::STRING  AS object_modified,
       om.value:objectDomain::STRING AS object_type
FROM SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY ah,
     LATERAL FLATTEN(INPUT => ah.objects_modified) om
WHERE ah.query_start_time >= DATEADD(day, -1, CURRENT_TIMESTAMP())
  AND om.value:objectName::STRING ILIKE 'CITRUSMART.LAB.%'
ORDER BY ah.query_start_time DESC;
