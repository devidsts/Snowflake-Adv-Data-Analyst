/*==============================================================================
 Lab 05 · ANSWERS
==============================================================================*/
USE ROLE sysadmin;
USE WAREHOUSE analyst_wh;
USE SCHEMA citrusmart.analytics;

-- Exercise 1
SELECT event_id,
       COALESCE(payload:device.os::STRING, 'unknown')          AS os,
       COALESCE(payload:device.app_version::STRING, 'unknown') AS app_version
FROM raw_events
ORDER BY event_id;

-- Exercise 2
SELECT i.value:sku::STRING AS sku, COUNT(*) AS times
FROM raw_events e, LATERAL FLATTEN(INPUT => e.payload:items) i
GROUP BY sku
ORDER BY times DESC
LIMIT 1;

-- Exercise 3
SELECT e.payload:promo.code::STRING AS promo_code,
       COUNT(DISTINCT e.event_id)   AS events,
       SUM(i.value:qty::NUMBER)     AS total_qty
FROM raw_events e, LATERAL FLATTEN(INPUT => e.payload:items) i
WHERE e.payload:promo IS NOT NULL
GROUP BY promo_code
ORDER BY promo_code;

-- Exercise 4
WITH sku_counts AS (
    SELECT channel, sku, COUNT(*) AS n,
           ROW_NUMBER() OVER (PARTITION BY channel ORDER BY COUNT(*) DESC, sku) AS rk
    FROM citrusmart.lab.v_event_items
    GROUP BY channel, sku
),
events AS (
    SELECT channel, COUNT(DISTINCT event_id) AS events
    FROM citrusmart.lab.v_event_items GROUP BY channel
)
SELECT OBJECT_CONSTRUCT(
           'channel',  e.channel,
           'events',   e.events,
           'top_skus', ARRAY_AGG(s.sku) WITHIN GROUP (ORDER BY s.rk)) AS doc
FROM events e
JOIN sku_counts s ON s.channel = e.channel AND s.rk <= 3
GROUP BY e.channel, e.events;

-- Exercise 5
SELECT GET(f.doc, '@supplier')::STRING AS supplier,
       GET(x.value, '@sku')::STRING    AS sku,
       SUM(GET(x.value, '@qty')::NUMBER) AS total_qty
FROM (SELECT PARSE_XML(xml_doc) AS doc FROM supplier_feed) f,
     LATERAL FLATTEN(INPUT => GET(f.doc, '$')) x
WHERE GET(x.value, '@')::STRING = 'item'
GROUP BY supplier, sku
HAVING SUM(GET(x.value, '@qty')::NUMBER) > 60
ORDER BY total_qty DESC;

-- Exercise 6
SELECT $1:REGION::STRING AS region, COUNT(*) AS customers
FROM @citrusmart.lab.lab05_stage/customers/ (FILE_FORMAT => 'citrusmart.lab.ff_parquet')
GROUP BY region
ORDER BY customers DESC;
