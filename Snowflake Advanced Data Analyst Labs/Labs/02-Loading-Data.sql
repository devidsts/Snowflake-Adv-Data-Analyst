/*==============================================================================
 Lab 02 · Loading data and fixing load errors
 SnowPro Advanced: Data Analyst · Module 3.1
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          40 minutes (20 walkthrough, 20 exercises)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 1.1 retrieve structured and semi-structured data · 1.6 load
                  from stages, Snowsight loads, DML, resolve import errors ·
                  2.1 CSV, JSON and Parquet into a consumable format
 No uploads needed: step 1 writes the "incoming" files to an internal stage
 for you, using COPY INTO <location> (unloading). Exercise 7 uses Snowsight
 with Data/stores.csv from the lab folder.
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.lab;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Create a named internal stage and put some "incoming" files on it
CREATE OR REPLACE STAGE lab02_stage COMMENT = 'Incoming files for Lab 02';

-- Good CSV files with a header row (one month of orders, split across files)
COPY INTO @lab02_stage/orders/orders_
FROM (SELECT order_id, TO_VARCHAR(order_ts, 'YYYY-MM-DD HH24:MI:SS') AS order_ts,
             customer_id, channel, status
      FROM citrusmart.analytics.orders
      WHERE order_date BETWEEN '2026-10-01' AND '2026-10-31')
FILE_FORMAT = (TYPE = CSV COMPRESSION = GZIP)
HEADER = TRUE
MAX_FILE_SIZE = 50000;

-- A late file from a partner system with three bad rows
COPY INTO @lab02_stage/orders/orders_partner_late.csv
FROM (SELECT * FROM (VALUES
        ('300001', '2026-10-30 10:15:00', '42',   'Partner', 'COMPLETED'),
        ('300002', '31/10/2026 11:00',    '43',   'Partner', 'COMPLETED'),   -- wrong timestamp format
        ('300003', '2026-10-31 09:05:00', 'n/a',  'Partner', 'COMPLETED'),   -- customer is not a number
        ('300004', '2026-10-31 12:40:00', '44',   'Partner', 'COMPLETED'),
        ('3000X5', '2026-10-31 13:10:00', '45',   'Partner', 'COMPLETED')    -- order id is not a number
      ) AS v (order_id, order_ts, customer_id, channel, status))
FILE_FORMAT = (TYPE = CSV COMPRESSION = NONE)
HEADER = TRUE
SINGLE = TRUE
OVERWRITE = TRUE;

-- JSON events and a Parquet product file
COPY INTO @lab02_stage/events/events_
FROM (SELECT payload FROM citrusmart.analytics.raw_events)
FILE_FORMAT = (TYPE = JSON);

COPY INTO @lab02_stage/products/products_
FROM (SELECT product_id, sku, product_name, category, brand, unit_cost FROM citrusmart.analytics.products)
FILE_FORMAT = (TYPE = PARQUET)
HEADER = TRUE;                          -- keep real column names in the Parquet file

LIST @lab02_stage;

-- 2. File formats describe how to read a file. Define them once, reuse everywhere.
CREATE OR REPLACE FILE FORMAT ff_orders_csv
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    NULL_IF = ('', 'NULL')
    TIMESTAMP_FORMAT = 'YYYY-MM-DD HH24:MI:SS';

CREATE OR REPLACE FILE FORMAT ff_json    TYPE = JSON;
CREATE OR REPLACE FILE FORMAT ff_parquet TYPE = PARQUET;

-- 3. Look before you load: query staged files directly with $1, $2, ...
SELECT METADATA$FILENAME AS file_name, METADATA$FILE_ROW_NUMBER AS row_no,
       $1 AS order_id, $2 AS order_ts, $3 AS customer_id
FROM @lab02_stage/orders/ (FILE_FORMAT => 'ff_orders_csv', PATTERN => '.*partner.*')
LIMIT 10;

-- 4. The target table
CREATE OR REPLACE TABLE orders_landing (
    order_id      NUMBER(8),
    order_ts      TIMESTAMP_NTZ,
    customer_id   NUMBER(6),
    channel       VARCHAR(8),
    status        VARCHAR(10)
);

-- 5. VALIDATION_MODE checks files without loading anything
COPY INTO orders_landing
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
PATTERN = '.*partner.*'
VALIDATION_MODE = RETURN_ERRORS;

-- WHAT TO NOTICE: each error row names the file, line, column and reason.
-- Nothing was loaded: SELECT COUNT(*) FROM orders_landing; returns 0.

-- 6. Load with ON_ERROR = CONTINUE: good rows load, bad rows are skipped
COPY INTO orders_landing
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
ON_ERROR = CONTINUE;

-- The COPY result shows rows_parsed, rows_loaded and errors_seen per file.
-- VALIDATE returns the rejected rows of that load:
SELECT * FROM TABLE(VALIDATE(orders_landing, JOB_ID => '_last'));

-- 7. Load metadata: COPY skips files it has already loaded (kept for 64 days)
COPY INTO orders_landing
FROM @lab02_stage/orders/
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
ON_ERROR = CONTINUE;                    -- 0 files loaded: all already loaded

SELECT file_name, row_count, row_parsed, error_count, first_error_message, status
FROM TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
        TABLE_NAME => 'ORDERS_LANDING',
        START_TIME => DATEADD(hour, -1, CURRENT_TIMESTAMP())))
ORDER BY last_load_time;

-- 8. Two ways to handle messy files
-- (a) Transform during the COPY. Only a subset of functions is allowed here
--     (casts, TO_* conversions, IFF, NVL, NULLIF, SPLIT_PART, ...), and no WHERE,
--     JOIN or GROUP BY. Bad rows still fail, so pair it with ON_ERROR.
CREATE OR REPLACE TABLE orders_partner_strict (
    order_id      NUMBER(8),
    order_ts      TIMESTAMP_NTZ,
    customer_id   NUMBER(6),
    channel       VARCHAR(8),
    source_file   VARCHAR,
    loaded_at     TIMESTAMP_LTZ
);

COPY INTO orders_partner_strict
FROM (SELECT $1, TO_TIMESTAMP_NTZ($2, 'YYYY-MM-DD HH24:MI:SS'), $3, $4,
             METADATA$FILENAME, METADATA$START_SCAN_TIME
      FROM @lab02_stage/orders/)
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
PATTERN = '.*partner.*'
ON_ERROR = CONTINUE;

-- (b) Land everything as text first, then clean with TRY_ functions in SQL (ELT).
--     Every row arrives, and you decide what to do with the values that don't parse.
CREATE OR REPLACE TABLE orders_partner_raw (
    order_id      VARCHAR,
    order_ts      VARCHAR,
    customer_id   VARCHAR,
    channel       VARCHAR,
    source_file   VARCHAR,
    loaded_at     TIMESTAMP_LTZ
);

COPY INTO orders_partner_raw
FROM (SELECT $1, $2, $3, $4, METADATA$FILENAME, METADATA$START_SCAN_TIME FROM @lab02_stage/orders/)
FILE_FORMAT = (FORMAT_NAME = 'ff_orders_csv')
PATTERN = '.*partner.*';

CREATE OR REPLACE TABLE orders_partner AS
SELECT TRY_TO_NUMBER(order_id)                                      AS order_id,
       COALESCE(TRY_TO_TIMESTAMP_NTZ(order_ts, 'YYYY-MM-DD HH24:MI:SS'),
                TRY_TO_TIMESTAMP_NTZ(order_ts, 'DD/MM/YYYY HH24:MI'))  AS order_ts,
       TRY_TO_NUMBER(customer_id)                                   AS customer_id,
       channel, source_file, loaded_at
FROM orders_partner_raw;

SELECT * FROM orders_partner ORDER BY order_id;

-- WHAT TO NOTICE: (a) loaded 2 of 5 rows. (b) kept all 5, recovered the
-- day-first timestamp, and left NULLs where a value could not be parsed.

-- 9. Semi-structured: JSON into a VARIANT column
CREATE OR REPLACE TABLE events_landing (payload VARIANT, source_file VARCHAR);

COPY INTO events_landing (payload, source_file)
FROM (SELECT $1, METADATA$FILENAME FROM @lab02_stage/events/)
FILE_FORMAT = (FORMAT_NAME = 'ff_json');

SELECT payload:order_id::NUMBER AS order_id, payload:customer.tier::STRING AS tier
FROM events_landing LIMIT 5;

-- 10. Parquet: let INFER_SCHEMA build the table, then load by column name
SELECT * FROM TABLE(INFER_SCHEMA(LOCATION => '@lab02_stage/products/', FILE_FORMAT => 'ff_parquet'));

CREATE OR REPLACE TABLE products_landing
USING TEMPLATE (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*))
    FROM TABLE(INFER_SCHEMA(LOCATION => '@lab02_stage/products/', FILE_FORMAT => 'ff_parquet'))
);

COPY INTO products_landing
FROM @lab02_stage/products/
FILE_FORMAT = (FORMAT_NAME = 'ff_parquet')
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;

SELECT * FROM products_landing LIMIT 5;

-- 11. General DML on loaded data
UPDATE orders_landing SET status = 'CANCELLED' WHERE order_id = 300004;
DELETE FROM orders_landing WHERE customer_id IS NULL;
INSERT INTO orders_landing (order_id, order_ts, customer_id, channel, status)
VALUES (300099, '2026-10-31 18:00:00', 46, 'Partner', 'COMPLETED');

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Run VALIDATION_MODE = RETURN_2_ROWS against the partner file to
-- preview how its first two data rows would be parsed. What do you see?
-- YOUR ANSWER:


-- Exercise 2: Truncate ORDERS_LANDING, then reload ONLY the partner file with
-- ON_ERROR = SKIP_FILE. How many rows load, and why?
-- YOUR ANSWER:


-- Exercise 3: Truncate ORDERS_LANDING, load the partner file with ON_ERROR = CONTINUE,
-- then run exactly the same COPY again. Why does the second run load nothing?
-- Write the COPY option that would force a reload, and explain its risk.
-- YOUR ANSWER:


-- Exercise 4: Using the JSON files on the stage, load a table EVENT_ITEMS_FLAT with
-- one row per event (not per item) and columns event_id, event_ts (as
-- TIMESTAMP_NTZ), customer_id and channel, transforming during the COPY.
-- YOUR ANSWER:


-- Exercise 5: Define a CSV file format with PARSE_HEADER = TRUE, then load the
-- October order files into a new table ORDERS_BY_NAME using
-- MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE. Create the table first with the five
-- column names that appear in the file header.
-- YOUR ANSWER:


-- Exercise 6: Write a MERGE that upserts ORDERS_PARTNER into ORDERS_LANDING on
-- order_id: update channel when matched, insert when not matched. Skip rows
-- whose order_id or order_ts is NULL.
-- YOUR ANSWER:


-- Exercise 7 (Snowsight): Load Data/stores.csv from the lab folder into a NEW
-- table CITRUSMART.LAB.STORES with + Create » Table » From File. Review the
-- inferred columns before loading. Then confirm the row count here.
-- YOUR ANSWER:
