/*==============================================================================
 Lab 02 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- Exercise 1
COPY INTO orders_landing
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
PATTERN = '.*partner.*'
VALIDATION_MODE = RETURN_2_ROWS;
-- Row 300001 parses cleanly; the second row fails on the timestamp, so the
-- preview stops with that error. VALIDATION_MODE never loads anything.

-- Exercise 2
TRUNCATE TABLE orders_landing;
COPY INTO orders_landing
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
PATTERN = '.*partner.*'
ON_ERROR = SKIP_FILE;
-- 0 rows. SKIP_FILE skips the whole file when it contains any error, and the
-- partner file has three bad rows. (TRUNCATE also clears the table's load
-- metadata, which is why the file was considered at all.)

-- Exercise 3
TRUNCATE TABLE orders_landing;
COPY INTO orders_landing
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
PATTERN = '.*partner.*'
ON_ERROR = CONTINUE;                    -- loads the 2 good rows
COPY INTO orders_landing
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
PATTERN = '.*partner.*'
ON_ERROR = CONTINUE;                    -- "Copy executed with 0 files processed"
-- Snowflake keeps load metadata per table for 64 days and skips files it has
-- already loaded (fully or partially). FORCE = TRUE reloads files regardless of
-- load metadata; the risk is loading the same rows twice (duplicates).
-- COPY INTO orders_landing FROM @lab02_stage/orders/ ... FORCE = TRUE;

-- Exercise 4
CREATE OR REPLACE TABLE event_items_flat (
    event_id     NUMBER,
    event_ts     TIMESTAMP_NTZ,
    customer_id  NUMBER,
    channel      VARCHAR
);
COPY INTO event_items_flat
FROM (SELECT $1:event_id::NUMBER,
             TO_TIMESTAMP_NTZ($1:event_ts::STRING),
             $1:customer.id::NUMBER,
             $1:channel::STRING
      FROM @lab02_stage/events/)
FILE_FORMAT = (FORMAT_NAME = 'ff_json');
SELECT * FROM event_items_flat LIMIT 10;

-- Exercise 5
CREATE OR REPLACE FILE FORMAT ff_orders_csv_header
    TYPE = CSV
    PARSE_HEADER = TRUE                 -- use the header row as column names (no SKIP_HEADER)
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TIMESTAMP_FORMAT = 'YYYY-MM-DD HH24:MI:SS';

CREATE OR REPLACE TABLE orders_by_name (
    status        VARCHAR(10),          -- column order does not matter when matching by name
    channel       VARCHAR(8),
    customer_id   NUMBER(6),
    order_ts      TIMESTAMP_NTZ,
    order_id      NUMBER(8)
);
COPY INTO orders_by_name
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv_header')
PATTERN = '.*orders_[0-9_]+[.]csv[.]gz'
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;
SELECT COUNT(*) FROM orders_by_name;

-- Exercise 6
MERGE INTO orders_landing t
USING (SELECT * FROM orders_partner WHERE order_id IS NOT NULL AND order_ts IS NOT NULL) s
   ON t.order_id = s.order_id
WHEN MATCHED THEN UPDATE SET t.channel = s.channel
WHEN NOT MATCHED THEN INSERT (order_id, order_ts, customer_id, channel, status)
                      VALUES (s.order_id, s.order_ts, s.customer_id, s.channel, 'COMPLETED');

-- Exercise 7
SELECT COUNT(*) AS stores FROM citrusmart.lab.stores;     -- 25
