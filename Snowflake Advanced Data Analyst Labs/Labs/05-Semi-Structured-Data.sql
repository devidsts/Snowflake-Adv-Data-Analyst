/*==============================================================================
 Lab 05 · Semi-structured data: JSON, Parquet and XML
 SnowPro Advanced: Data Analyst · Module 4.1
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Time:          30 minutes (15 walkthrough, 15 exercises)
 Before you start: run Setup/00-Lab-Setup.sql.
 Exam objectives: 2.1 CSV, JSON, Parquet, XML into a consumable format ·
                  2.3 traverse, flatten, transform and nest semi-structured data
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- =============================================================================
-- PART 1 · WALKTHROUGH
-- =============================================================================

-- 1. Look at one JSON document
SELECT payload FROM raw_events WHERE event_id = 3;

-- 2. Path notation and casting. Without a cast, values come back as VARIANT
--    (strings keep their double quotes).
SELECT payload:order_id                     AS order_id_variant,
       payload:order_id::NUMBER             AS order_id,
       payload:customer.tier::STRING        AS tier,          -- dot for nested keys
       payload['customer']['id']::NUMBER    AS customer_id,   -- bracket form also works
       payload:items[0].sku::STRING         AS first_sku,     -- arrays are 0-based
       TO_TIMESTAMP_NTZ(payload:event_ts::STRING) AS event_ts
FROM citrusmart.analytics.raw_events
LIMIT 5;

-- 3. Missing keys vs. JSON null. Here promo/device keys are simply absent.
SELECT COUNT(*)                                        AS events,
       COUNT(payload:promo)                            AS with_promo,
       COUNT_IF(payload:device IS NULL)                AS no_device_key,
       ARRAY_SIZE(OBJECT_KEYS(ANY_VALUE(payload)))     AS keys_in_one_event
FROM citrusmart.analytics.raw_events;

SELECT DISTINCT TYPEOF(payload:items) AS items_type, TYPEOF(payload:customer) AS customer_type
FROM citrusmart.analytics.raw_events;

-- 4. FLATTEN: one row per array element
SELECT e.event_id,
       i.index                    AS line_index,
       i.value:sku::STRING        AS sku,
       i.value:qty::NUMBER        AS qty,
       i.value:price::NUMBER(8,2) AS price
FROM citrusmart.analytics.raw_events e,
     LATERAL FLATTEN(INPUT => e.payload:items) i
WHERE e.event_id <= 3;

-- OUTER => TRUE keeps rows whose input is missing or empty. Only every third
-- event has a promo object (two keys: code, pct_off); FLATTEN on an object
-- returns one row per key.
SELECT COUNT(DISTINCT e.event_id) AS events_inner, COUNT(*) AS rows_inner
FROM citrusmart.analytics.raw_events e, LATERAL FLATTEN(INPUT => e.payload:promo) f;
SELECT COUNT(DISTINCT e.event_id) AS events_outer, COUNT(*) AS rows_outer
FROM citrusmart.analytics.raw_events e, LATERAL FLATTEN(INPUT => e.payload:promo, OUTER => TRUE) f;
-- Expect 166 events / 332 rows without OUTER, and all 500 events with OUTER.

-- 5. Build a reusable relational view on top of the JSON
CREATE OR REPLACE VIEW citrusmart.lab.v_event_items AS
SELECT e.payload:event_id::NUMBER                       AS event_id,
       TO_TIMESTAMP_NTZ(e.payload:event_ts::STRING)     AS event_ts,
       e.payload:customer.id::NUMBER                    AS customer_id,
       e.payload:channel::STRING                        AS channel,
       e.payload:promo.code::STRING                     AS promo_code,
       i.value:sku::STRING                              AS sku,
       i.value:qty::NUMBER                              AS qty,
       i.value:price::NUMBER(8,2)                       AS price
FROM citrusmart.analytics.raw_events e,
     LATERAL FLATTEN(INPUT => e.payload:items) i;

SELECT channel, COUNT(*) AS lines, SUM(qty * price) AS revenue
FROM citrusmart.lab.v_event_items GROUP BY channel;

-- 6. Nest: rows back into JSON with OBJECT_CONSTRUCT, ARRAY_AGG and OBJECT_AGG
SELECT customer_id,
       ARRAY_AGG(OBJECT_CONSTRUCT('sku', sku, 'qty', qty)) WITHIN GROUP (ORDER BY sku) AS basket
FROM citrusmart.lab.v_event_items
WHERE customer_id < 20
GROUP BY customer_id;

-- OBJECT_AGG turns key/value rows into one object: revenue per channel per customer
SELECT customer_id,
       OBJECT_AGG(channel, revenue::VARIANT) AS revenue_by_channel
FROM (SELECT customer_id, channel, SUM(qty * price) AS revenue
      FROM citrusmart.lab.v_event_items WHERE customer_id < 20
      GROUP BY customer_id, channel)
GROUP BY customer_id;

-- 7. Parquet: Snowflake reads each Parquet row as one OBJECT in $1
CREATE OR REPLACE STAGE citrusmart.lab.lab05_stage;
COPY INTO @citrusmart.lab.lab05_stage/customers/
FROM (SELECT customer_id, region, segment, signup_date FROM customers)
FILE_FORMAT = (TYPE = PARQUET)
HEADER = TRUE;

CREATE OR REPLACE FILE FORMAT citrusmart.lab.ff_parquet TYPE = PARQUET;

SELECT $1                                AS whole_row,
       $1:CUSTOMER_ID::NUMBER            AS customer_id,
       $1:REGION::STRING                 AS region
FROM @citrusmart.lab.lab05_stage/customers/ (FILE_FORMAT => 'citrusmart.lab.ff_parquet')
LIMIT 5;

-- 8. XML: parse text into an OBJECT, then read elements and attributes
SELECT xml_doc FROM supplier_feed WHERE feed_id = 1;

SELECT feed_id,
       PARSE_XML(xml_doc)                                   AS doc,
       GET(PARSE_XML(xml_doc), '@id')::STRING               AS delivery_id,      -- attribute of the root
       GET(PARSE_XML(xml_doc), '@supplier')::STRING         AS supplier,
       GET(XMLGET(PARSE_XML(xml_doc), 'dock'), '$')::NUMBER  AS dock              -- element text
FROM supplier_feed
LIMIT 5;

-- Repeated <item> elements: FLATTEN the root's content ($), keep the item elements
SELECT f.feed_id,
       GET(f.doc, '@supplier')::STRING         AS supplier,
       GET(x.value, '@sku')::STRING            AS sku,
       GET(x.value, '@qty')::NUMBER            AS qty,
       GET(x.value, '@unit_cost')::NUMBER(8,2) AS unit_cost
FROM (SELECT feed_id, PARSE_XML(xml_doc) AS doc FROM supplier_feed) f,
     LATERAL FLATTEN(INPUT => GET(f.doc, '$')) x
WHERE GET(x.value, '@')::STRING = 'item'
ORDER BY f.feed_id
LIMIT 10;

-- 9. Delimited text inside a column: SPLIT_TO_TABLE and STRTOK_TO_ARRAY
SELECT t.value AS word
FROM TABLE(SPLIT_TO_TABLE('fresh,organic,local', ',')) t;

SELECT STRTOK_TO_ARRAY('fresh organic local', ' ') AS tags;

-- =============================================================================
-- PART 2 · EXERCISES
-- =============================================================================

-- Exercise 1: Return event_id, the operating system and the app version for every
-- event, showing 'unknown' when the device block is missing.
-- YOUR ANSWER:


-- Exercise 2: Which SKU appears most often across all event items? Use FLATTEN.
-- YOUR ANSWER:


-- Exercise 3: For each promo code, count events and total item quantity.
-- Events without a promo should not appear.
-- YOUR ANSWER:


-- Exercise 4: Build one JSON document per channel that looks like
-- {"channel": "web", "events": 250, "top_skus": ["SKU-...", "SKU-...", "SKU-..."]}
-- where top_skus are the three most frequent SKUs for that channel.
-- YOUR ANSWER:


-- Exercise 5: From SUPPLIER_FEED, total the delivered quantity by supplier and
-- SKU, then show only rows where the total quantity is over 60.
-- YOUR ANSWER:


-- Exercise 6: Query the Parquet files on @lab05_stage and count customers by
-- region straight from the stage, without loading them.
-- YOUR ANSWER:
