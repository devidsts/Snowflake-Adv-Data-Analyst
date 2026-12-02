/*==============================================================================
 SnowPro Advanced: Data Analyst (DAA-C01) · Lab setup
 Copyright © 2026 Innovation In Software Corporation. All rights reserved.

 Builds CITRUSMART, a fictional grocery chain, in YOUR Snowflake account.
 Every row is generated here (no uploads), and the data is deterministic:
 the same script gives the same rows in every account.

 Run once, top to bottom, before Lab 01. About 2 minutes on an X-Small warehouse.
 Account: a Snowflake trial or Enterprise Edition account where you can use
 ACCOUNTADMIN (Part A). Everything else runs as SYSADMIN (Part B).

 What it builds (database CITRUSMART):
   ANALYTICS  CUSTOMERS, PRODUCTS, PRICE_HISTORY, ORDERS, ORDER_ITEMS, SALES,
              DAILY_REVENUE, WEB_EVENTS, EMPLOYEES, PRODUCT_REVIEWS,
              RAW_EVENTS (JSON), SUPPLIER_FEED (XML text)
   RAW        CUSTOMERS_RAW (deliberately messy, for Lab 06)
   PARTNER    REGION_WEATHER (stands in for data you would get from a share)
   LAB        empty: your own objects go here
 Data covers 2025-01-01 to 2026-10-31. Stories planted for the labs:
   * Mobile orders in the West region drop by 70% in October 2026
   * One-day revenue spike on 2026-09-21 and a payment outage dip on 2026-09-08
   * About 4% of web sessions record funnel steps out of order
==============================================================================*/

-- =============================================================================
-- PART A · ACCOUNTADMIN: account-level grants the labs need
-- =============================================================================
USE ROLE accountadmin;

-- Tasks and alerts (Lab 03, Lab 12). SYSADMIN does not hold these by default.
GRANT EXECUTE TASK, EXECUTE MANAGED TASK   ON ACCOUNT TO ROLE sysadmin;
GRANT EXECUTE ALERT, EXECUTE MANAGED ALERT ON ACCOUNT TO ROLE sysadmin;

-- Data metric functions (Lab 06) and reading their results
GRANT EXECUTE DATA METRIC FUNCTION ON ACCOUNT TO ROLE sysadmin;
GRANT APPLICATION ROLE SNOWFLAKE.DATA_QUALITY_MONITORING_VIEWER TO ROLE sysadmin;

-- Masking and row access policies (Lab 12)
GRANT APPLY MASKING POLICY, APPLY ROW ACCESS POLICY ON ACCOUNT TO ROLE sysadmin;

-- Shares and Marketplace listings (Lab 04, Lab 12)
GRANT CREATE SHARE, IMPORT SHARE ON ACCOUNT TO ROLE sysadmin;

-- Account usage views (Lab 08: query history and acceleration eligibility)
GRANT IMPORTED PRIVILEGES ON DATABASE SNOWFLAKE TO ROLE sysadmin;

-- Cortex AI functions (Lab 11). USE AI FUNCTIONS and SNOWFLAKE.CORTEX_USER are
-- granted to PUBLIC by default. If AI_COMPLETE reports that a model is not
-- available in your region, allow cross-region inference:
-- ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';

-- =============================================================================
-- PART B · SYSADMIN: warehouse, database and data
-- =============================================================================
USE ROLE sysadmin;

CREATE WAREHOUSE IF NOT EXISTS analyst_wh
    WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE INITIALLY_SUSPENDED = TRUE
    COMMENT = 'DAA-C01 labs';
USE WAREHOUSE analyst_wh;

CREATE OR REPLACE DATABASE citrusmart COMMENT = 'CitrusMart grocery chain (synthetic) for DAA-C01 labs';
CREATE SCHEMA citrusmart.analytics COMMENT = 'Curated tables used by most labs';
CREATE SCHEMA citrusmart.raw       COMMENT = 'Raw landing data (messy on purpose)';
CREATE SCHEMA citrusmart.partner   COMMENT = 'Simulates data received from a partner share';
CREATE SCHEMA citrusmart.lab       COMMENT = 'Your own objects';
DROP SCHEMA IF EXISTS citrusmart.public;
USE SCHEMA citrusmart.analytics;

-- -----------------------------------------------------------------------------
-- Helper idea used throughout: UNIFORM(lo, hi, HASH(key, 'salt')) returns the
-- same "random" value for the same key every time, so the data is repeatable.
-- -----------------------------------------------------------------------------

-- CUSTOMERS: 2,000 loyalty members, numbered in sign-up order (2024-07-01 onward)
CREATE OR REPLACE TABLE customers (
    customer_id   NUMBER(6)    NOT NULL,
    first_name    VARCHAR(30),
    last_name     VARCHAR(30),
    email         VARCHAR(80),
    region        VARCHAR(10),
    segment       VARCHAR(12),
    loyalty_tier  VARCHAR(8),
    birth_year    NUMBER(4),
    signup_date   DATE,
    CONSTRAINT pk_customers PRIMARY KEY (customer_id)
) COMMENT = 'One row per loyalty member';

INSERT INTO customers
WITH g AS (SELECT SEQ4() + 1 AS id FROM TABLE(GENERATOR(ROWCOUNT => 2000)))
SELECT id,
       ARRAY_CONSTRUCT('Ava','Ben','Chloe','Diego','Ella','Farah','Gus','Hana','Ivan','Jade',
                       'Kofi','Lena','Mateo','Nia','Omar','Priya','Quinn','Rosa','Sam','Tara')
           [UNIFORM(0, 19, HASH(id, 'fn'))::INT]::VARCHAR,
       ARRAY_CONSTRUCT('Adams','Brooks','Chen','Diaz','Evans','Fischer','Garcia','Hughes','Ito','Jones',
                       'Khan','Lopez','Moreau','Nguyen','Okafor','Patel','Reyes','Silva','Tanaka','Walsh')
           [UNIFORM(0, 19, HASH(id, 'ln'))::INT]::VARCHAR,
       'member' || id || '@example.com',
       CASE WHEN UNIFORM(1, 100, HASH(id, 'rg')) <= 24 THEN 'North'
            WHEN UNIFORM(1, 100, HASH(id, 'rg')) <= 44 THEN 'South'
            WHEN UNIFORM(1, 100, HASH(id, 'rg')) <= 64 THEN 'East'
            WHEN UNIFORM(1, 100, HASH(id, 'rg')) <= 84 THEN 'West'
            ELSE 'Central' END,
       CASE WHEN UNIFORM(1, 100, HASH(id, 'sg')) <= 45 THEN 'Family'
            WHEN UNIFORM(1, 100, HASH(id, 'sg')) <= 75 THEN 'Single'
            WHEN UNIFORM(1, 100, HASH(id, 'sg')) <= 92 THEN 'Senior'
            ELSE 'Business' END,
       CASE WHEN UNIFORM(1, 100, HASH(id, 'tr')) <= 60 THEN 'Bronze'
            WHEN UNIFORM(1, 100, HASH(id, 'tr')) <= 88 THEN 'Silver'
            ELSE 'Gold' END,
       UNIFORM(1945, 2004, HASH(id, 'by')),
       DATEADD(day, FLOOR((id - 1) * 850 / 2000), '2024-07-01'::DATE)
FROM g;

-- PRODUCTS: 60 products in 6 categories
CREATE OR REPLACE TABLE products (
    product_id    NUMBER(4)    NOT NULL,
    sku           VARCHAR(10),
    product_name  VARCHAR(40),
    category      VARCHAR(12),
    brand         VARCHAR(20),
    unit_cost     NUMBER(8,2),
    CONSTRAINT pk_products PRIMARY KEY (product_id)
) COMMENT = 'Product catalog; prices change over time, see PRICE_HISTORY';

INSERT INTO products
WITH g AS (SELECT SEQ4() + 1 AS id FROM TABLE(GENERATOR(ROWCOUNT => 60)))
SELECT id,
       'SKU-' || LPAD(id::VARCHAR, 3, '0'),
       ARRAY_CONSTRUCT('Valencia Oranges','Meyer Lemons','Key Limes','Pink Grapefruit','Mandarins',
                       'Whole Milk','Greek Yogurt','Cheddar Block','Butter','Oat Milk',
                       'Sourdough Loaf','Bagels 6-Pack','Croissants','Rye Bread','Muffins',
                       'Frozen Berries','Veggie Pizza','Ice Cream Pint','Frozen Peas','Fish Fillets',
                       'Orange Juice','Sparkling Water','Cold Brew','Kombucha','Green Tea',
                       'Dish Soap','Paper Towels','Laundry Pods','Trash Bags','Sponges')
           [MOD(id - 1, 30)::INT]::VARCHAR || IFF(id > 30, ' (Organic)', ''),
       ARRAY_CONSTRUCT('Produce','Dairy','Bakery','Frozen','Beverages','Household')[FLOOR(MOD(id - 1, 30) / 5)::INT]::VARCHAR,
       IFF(id > 30, 'CitrusMart Organic', ARRAY_CONSTRUCT('Sunny Groves','Valley Farms','Hearth & Co','Polar Pantry','Brightwater','HomeWise')
           [FLOOR(MOD(id - 1, 30) / 5)::INT]::VARCHAR),
       ROUND(UNIFORM(80, 900, HASH(id, 'cost')) / 100 * IFF(id > 30, 1.3, 1), 2)
FROM g;

-- PRICE_HISTORY: each product's shelf price changes about every 90 days (used with ASOF JOIN)
CREATE OR REPLACE TABLE price_history (
    product_id    NUMBER(4)     NOT NULL,
    effective_ts  TIMESTAMP_NTZ NOT NULL,
    list_price    NUMBER(8,2)   NOT NULL,
    CONSTRAINT fk_price_product FOREIGN KEY (product_id) REFERENCES products (product_id)
) COMMENT = 'Shelf price per product, effective from EFFECTIVE_TS until the next change';

INSERT INTO price_history
WITH k AS (SELECT SEQ4() AS step FROM TABLE(GENERATOR(ROWCOUNT => 10)))
SELECT p.product_id,
       DATEADD(day, k.step * 90 + IFF(k.step = 0, 0, MOD(p.product_id * 7, 60)), '2024-07-01'::TIMESTAMP_NTZ),
       ROUND(p.unit_cost * (1.45 + 0.025 * k.step + UNIFORM(-4, 4, HASH(p.product_id, k.step, 'px')) / 100), 2)
FROM products p CROSS JOIN k;

-- ORDERS: about 40,000 orders. Each member orders at their own pace from sign-up
-- until they lapse (Gold members stay longest), so growth, retention and churn
-- come out of the data naturally. Weekends and December are busier.
CREATE OR REPLACE TABLE orders (
    order_id      NUMBER(8)     NOT NULL,
    order_ts      TIMESTAMP_NTZ NOT NULL,
    order_date    DATE          NOT NULL,
    customer_id   NUMBER(6)     NOT NULL,
    channel       VARCHAR(8),
    status        VARCHAR(10),
    CONSTRAINT pk_orders PRIMARY KEY (order_id),
    CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id) REFERENCES customers (customer_id)
) COMMENT = 'One row per order; STATUS is COMPLETED, RETURNED or CANCELLED';

INSERT INTO orders
WITH member AS (
    SELECT customer_id, signup_date,
           -- days until the member lapses: random, longer for higher tiers, shorter for Business
           LEAST(900, 45 + FLOOR(-LN(UNIFORM(0.0005::FLOAT, 1::FLOAT, HASH(customer_id, 'life'))) * 420
                      * DECODE(loyalty_tier, 'Bronze', 0.7, 'Silver', 1.1, 'Gold', 1.8)
                      * IFF(segment = 'Business', 0.8, 1.0)))                       AS lifetime_days,
           -- orders per week while active
           (0.45 + UNIFORM(0::FLOAT, 0.9::FLOAT, HASH(customer_id, 'rate')))
               * DECODE(loyalty_tier, 'Bronze', 0.85, 'Silver', 1.1, 'Gold', 1.4)     AS rate_per_week,
           CASE WHEN UNIFORM(1, 100, HASH(customer_id, 'pc')) <= 45 THEN 'Store'
                WHEN UNIFORM(1, 100, HASH(customer_id, 'pc')) <= 70 THEN 'Web'
                WHEN UNIFORM(1, 100, HASH(customer_id, 'pc')) <= 90 THEN 'Mobile'
                ELSE 'Partner' END                                                  AS usual_channel
    FROM customers
),
nums AS (SELECT SEQ4() AS k FROM TABLE(GENERATOR(ROWCOUNT => 200))),
candidate AS (
    SELECT m.customer_id, m.usual_channel, n.k,
           DATEADD(day, FLOOR((n.k + UNIFORM(0::FLOAT, 0.9::FLOAT, HASH(m.customer_id, n.k, 'jit'))) * 7 / m.rate_per_week),
                   m.signup_date) AS d
    FROM member m
    JOIN nums n ON n.k < FLOOR(m.lifetime_days * m.rate_per_week / 7) + 1
),
kept AS (
    SELECT * FROM candidate
    WHERE d BETWEEN '2025-01-01' AND '2026-10-31'
      -- seasonality: weekday and non-December orders are thinned out
      AND UNIFORM(0::FLOAT, 1::FLOAT, HASH(customer_id, k, 'keep'))
          < IFF(DAYOFWEEKISO(d) >= 6, 1.0, 0.77) * IFF(MONTH(d) = 12, 1.0, 0.8)
),
numbered AS (
    SELECT *, 100000 + ROW_NUMBER() OVER (ORDER BY d, customer_id, k) AS order_id FROM kept
)
SELECT order_id,
       DATEADD(minute, UNIFORM(7 * 60, 21 * 60, HASH(order_id, 'min')), d::TIMESTAMP_NTZ),
       d,
       customer_id,
       IFF(UNIFORM(1, 100, HASH(order_id, 'ch')) <= 70, usual_channel,      -- mostly the member's usual channel
           ARRAY_CONSTRUCT('Store', 'Web', 'Mobile', 'Partner')[UNIFORM(0, 3, HASH(order_id, 'ch2'))::INT]::VARCHAR),
       CASE WHEN UNIFORM(1, 100, HASH(order_id, 'st')) <= 3 THEN 'CANCELLED'
            WHEN UNIFORM(1, 100, HASH(order_id, 'st')) <= 8 THEN 'RETURNED'
            ELSE 'COMPLETED' END
FROM numbered;

-- Planted story 1: a mobile app release breaks checkout in the West in October 2026
DELETE FROM orders o USING customers c
WHERE o.customer_id = c.customer_id
  AND c.region = 'West' AND o.channel = 'Mobile'
  AND o.order_date BETWEEN '2026-10-01' AND '2026-10-31'
  AND MOD(o.order_id, 10) < 7;

-- Planted story 2: payment outage on 2026-09-08 (most orders that day failed)
DELETE FROM orders
WHERE order_date = '2026-09-08' AND MOD(order_id, 10) < 8;

-- ORDER_ITEMS: 1 to 5 lines per order, priced from PRICE_HISTORY at the moment of the order
CREATE OR REPLACE TABLE order_items (
    order_item_id NUMBER(9)    NOT NULL,
    order_id      NUMBER(8)    NOT NULL,
    line_no       NUMBER(2)    NOT NULL,
    product_id    NUMBER(4)    NOT NULL,
    quantity      NUMBER(4)    NOT NULL,
    unit_price    NUMBER(8,2),
    discount_pct  NUMBER(4,2),
    line_amount   NUMBER(10,2),
    CONSTRAINT pk_order_items PRIMARY KEY (order_item_id),
    CONSTRAINT fk_items_order FOREIGN KEY (order_id) REFERENCES orders (order_id),
    CONSTRAINT fk_items_product FOREIGN KEY (product_id) REFERENCES products (product_id)
) COMMENT = 'One row per order line. LINE_AMOUNT = quantity x unit price x (1 - discount)';

INSERT INTO order_items
WITH lines AS (
    SELECT o.order_id, o.order_ts, n.line_no,
           1 + MOD(ABS(HASH(o.order_id, n.line_no, 'prod')), 60) AS product_id,
           1 + MOD(ABS(HASH(o.order_id, n.line_no, 'qty')), 4)   AS quantity,
           CASE MOD(ABS(HASH(o.order_id, n.line_no, 'disc')), 10) WHEN 0 THEN 0.20 WHEN 1 THEN 0.10 ELSE 0 END AS discount_pct
    FROM orders o
    JOIN (SELECT SEQ4() + 1 AS line_no FROM TABLE(GENERATOR(ROWCOUNT => 5))) n
      ON n.line_no <= 1 + MOD(ABS(HASH(o.order_id, 'lines')), 5)
)
SELECT ROW_NUMBER() OVER (ORDER BY l.order_id, l.line_no),
       l.order_id, l.line_no, l.product_id,
       -- Planted story 3: one bulk catering order day (quantities x 3) on 2026-09-21
       l.quantity * IFF(l.order_ts::DATE = '2026-09-21', 3, 1),
       ph.list_price,
       l.discount_pct,
       ROUND(l.quantity * IFF(l.order_ts::DATE = '2026-09-21', 3, 1) * ph.list_price * (1 - l.discount_pct), 2)
FROM lines l
ASOF JOIN price_history ph
    MATCH_CONDITION (l.order_ts >= ph.effective_ts)
    ON l.product_id = ph.product_id;

-- SALES: denormalized line-level fact for completed orders (used by many labs)
CREATE OR REPLACE TABLE sales COMMENT = 'Completed order lines joined to customer and product attributes' AS
SELECT oi.order_item_id,
       o.order_id,
       o.order_date,
       DATE_TRUNC('month', o.order_date)               AS order_month,
       o.channel,
       c.customer_id,
       c.region,
       c.segment,
       c.loyalty_tier,
       p.product_id,
       p.product_name,
       p.category,
       oi.quantity,
       oi.unit_price,
       oi.discount_pct,
       oi.line_amount                                   AS revenue,
       ROUND(oi.quantity * p.unit_cost, 2)              AS cost
FROM order_items oi
JOIN orders    o ON o.order_id    = oi.order_id
JOIN customers c ON c.customer_id = o.customer_id
JOIN products  p ON p.product_id  = oi.product_id
WHERE o.status = 'COMPLETED';

-- DAILY_REVENUE: gap-free daily series for forecasting and anomaly detection
CREATE OR REPLACE TABLE daily_revenue COMMENT = 'Completed revenue per day, every day present' AS
WITH spine AS (
    SELECT DATEADD(day, SEQ4(), '2025-01-01'::DATE) AS series_date
    FROM TABLE(GENERATOR(ROWCOUNT => 669))
)
SELECT s.series_date,
       ROUND(COALESCE(SUM(sa.revenue), 0), 2) AS revenue,
       COUNT(DISTINCT sa.order_id)            AS orders
FROM spine s
LEFT JOIN sales sa ON sa.order_date = s.series_date
GROUP BY s.series_date;

-- WEB_EVENTS: web and app sessions, May to October 2026 (funnel lab)
CREATE OR REPLACE TABLE web_events (
    session_id    NUMBER(8)     NOT NULL,
    customer_id   NUMBER(6),
    device        VARCHAR(8),
    event_type    VARCHAR(10)   NOT NULL,
    event_ts      TIMESTAMP_NTZ NOT NULL
) COMMENT = 'Funnel events: view, cart, checkout, purchase. A few sessions log steps out of order';

INSERT INTO web_events
WITH g AS (SELECT SEQ4() + 1 AS session_id FROM TABLE(GENERATOR(ROWCOUNT => 25000))),
s AS (
    SELECT session_id,
           UNIFORM(1, 2000, HASH(session_id, 'wc')) AS customer_id,
           IFF(UNIFORM(1, 100, HASH(session_id, 'dev')) <= 55, 'mobile', 'desktop') AS device,
           DATEADD(minute, UNIFORM(0, 184 * 24 * 60 - 1, HASH(session_id, 'wt')), '2026-05-01'::TIMESTAMP_NTZ) AS t0,
           UNIFORM(1, 100, HASH(session_id, 'roll')) AS roll,
           MOD(session_id, 25) = 0 AS glitch                       -- 4% log steps out of order
    FROM g
)
SELECT session_id, customer_id, device, 'view', t0 FROM s
UNION ALL
SELECT session_id, customer_id, device, 'cart',
       DATEADD(minute, IFF(glitch, 6, 2), t0) FROM s WHERE roll <= 45
UNION ALL
SELECT session_id, customer_id, device, 'checkout',
       DATEADD(minute, IFF(glitch, 3, 5), t0) FROM s WHERE roll <= 27 OR glitch
UNION ALL
SELECT session_id, customer_id, device, 'purchase',
       DATEADD(minute, 9, t0) FROM s WHERE roll <= 19 OR glitch;

-- EMPLOYEES: a management hierarchy (recursive CTE lab)
CREATE OR REPLACE TABLE employees (
    employee_id   NUMBER(4) NOT NULL,
    manager_id    NUMBER(4),
    employee_name VARCHAR(40),
    title         VARCHAR(40),
    department    VARCHAR(20),
    CONSTRAINT pk_employees PRIMARY KEY (employee_id)
) COMMENT = 'Org chart; MANAGER_ID is NULL for the CEO';

INSERT INTO employees VALUES
    (1,  NULL, 'Dana Reeves',   'Chief Executive Officer',  'Executive'),
    (2,  1,    'Marcus Webb',   'VP Stores',                'Stores'),
    (3,  1,    'Priya Nair',    'VP Analytics',             'Analytics'),
    (4,  1,    'Tom Alvarez',   'VP Supply Chain',          'Supply Chain'),
    (5,  2,    'Grace Lin',     'Regional Director East',   'Stores'),
    (6,  2,    'Owen Baptiste', 'Regional Director West',   'Stores'),
    (7,  3,    'Rita Kaur',     'Analytics Manager',        'Analytics'),
    (8,  3,    'Sam Okafor',    'Data Engineering Manager', 'Analytics'),
    (9,  4,    'Nina Petrov',   'Logistics Manager',        'Supply Chain'),
    (10, 5,    'Ben Cho',       'Store Manager',            'Stores'),
    (11, 5,    'Ada Muller',    'Store Manager',            'Stores'),
    (12, 6,    'Luis Ferreira', 'Store Manager',            'Stores'),
    (13, 7,    'Kim Sato',      'Senior Analyst',           'Analytics'),
    (14, 7,    'Jonas Vik',     'Analyst',                  'Analytics'),
    (15, 8,    'Mei Zhang',     'Data Engineer',            'Analytics'),
    (16, 9,    'Ravi Desai',    'Warehouse Lead',           'Supply Chain'),
    (17, 13,   'Ella Novak',    'Junior Analyst',           'Analytics');

-- PRODUCT_REVIEWS: short review texts (AI functions lab)
CREATE OR REPLACE TABLE product_reviews (
    review_id     NUMBER(6)  NOT NULL,
    product_id    NUMBER(4)  NOT NULL,
    customer_id   NUMBER(6),
    review_date   DATE,
    rating        NUMBER(1),
    review_text   VARCHAR(400),
    CONSTRAINT pk_reviews PRIMARY KEY (review_id)
) COMMENT = 'Customer product reviews (synthetic text)';

INSERT INTO product_reviews
WITH g AS (SELECT SEQ4() + 1 AS id FROM TABLE(GENERATOR(ROWCOUNT => 400))),
r AS (SELECT id, MOD(ABS(HASH(id, 'rt')), 6) AS tone, MOD(ABS(HASH(id, 'rx')), 8) AS topic FROM g)
SELECT id,
       1 + MOD(ABS(HASH(id, 'rp')), 60),
       UNIFORM(1, 2000, HASH(id, 'rc')),
       DATEADD(day, UNIFORM(0, 300, HASH(id, 'rd')), '2026-01-01'::DATE),
       ARRAY_CONSTRUCT(5, 4, 4, 3, 2, 1)[tone::INT]::INT,
       ARRAY_CONSTRUCT('Absolutely love it.', 'Really good value.', 'Fresh and tasty.',
                       'It was fine, nothing special.', 'Disappointed this time.', 'Would not buy again.')[tone::INT]::VARCHAR
       || ' ' ||
       ARRAY_CONSTRUCT('Delivery arrived early and everything was cold.',
                       'The price went up again since last month.',
                       'Packaging was damaged when it arrived.',
                       'Staff at the store helped me find it quickly.',
                       'The mobile app crashed twice at checkout.',
                       'Quality is consistent every week.',
                       'It was out of stock for days.',
                       'Great flavour, my kids ask for it.')[topic::INT]::VARCHAR
FROM r;

-- RAW_EVENTS: nested JSON order events (semi-structured lab)
CREATE OR REPLACE TABLE raw_events (
    event_id      NUMBER(6) NOT NULL,
    payload       VARIANT
) COMMENT = 'App order events as JSON. Some events have no promo or no device block';

INSERT INTO raw_events
WITH g AS (SELECT SEQ4() + 1 AS id FROM TABLE(GENERATOR(ROWCOUNT => 500)))
SELECT id,
       OBJECT_CONSTRUCT(                                   -- NULL values drop the key entirely
           'event_id',  id,
           'event_ts',  TO_VARCHAR(DATEADD(minute, UNIFORM(0, 40000, HASH(id, 'et')), '2026-09-01'::TIMESTAMP_NTZ), 'YYYY-MM-DD"T"HH24:MI:SS'),
           'order_id',  900000 + id,
           'customer',  OBJECT_CONSTRUCT('id', UNIFORM(1, 2000, HASH(id, 'ec')),
                                         'tier', ARRAY_CONSTRUCT('Bronze','Silver','Gold')[UNIFORM(0, 2, HASH(id, 'etr'))::INT]),
           'channel',   ARRAY_CONSTRUCT('web','mobile')[UNIFORM(0, 1, HASH(id, 'ech'))::INT],
           'device',    IFF(MOD(id, 7) = 0, NULL,
                            OBJECT_CONSTRUCT('os', ARRAY_CONSTRUCT('iOS','Android','Windows','macOS')[UNIFORM(0, 3, HASH(id, 'eos'))::INT],
                                             'app_version', '5.' || UNIFORM(0, 4, HASH(id, 'eav')))),
           'promo',     IFF(MOD(id, 3) = 0, OBJECT_CONSTRUCT('code', 'CITRUS' || MOD(id, 5), 'pct_off', 10), NULL),
           'items',     ARRAY_CONSTRUCT(
                            OBJECT_CONSTRUCT('sku', 'SKU-' || LPAD((1 + MOD(ABS(HASH(id, 'i1')), 60))::VARCHAR, 3, '0'),
                                             'qty', 1 + MOD(ABS(HASH(id, 'q1')), 4),
                                             'price', ROUND(UNIFORM(150, 1200, HASH(id, 'p1')) / 100, 2)),
                            OBJECT_CONSTRUCT('sku', 'SKU-' || LPAD((1 + MOD(ABS(HASH(id, 'i2')), 60))::VARCHAR, 3, '0'),
                                             'qty', 1 + MOD(ABS(HASH(id, 'q2')), 3),
                                             'price', ROUND(UNIFORM(150, 1200, HASH(id, 'p2')) / 100, 2)))
       )
FROM g;

-- SUPPLIER_FEED: deliveries from suppliers as XML text (semi-structured lab)
CREATE OR REPLACE TABLE supplier_feed (
    feed_id       NUMBER(6)     NOT NULL,
    received_ts   TIMESTAMP_NTZ,
    xml_doc       VARCHAR
) COMMENT = 'Supplier delivery notes as XML strings, one delivery per row';

INSERT INTO supplier_feed
WITH g AS (SELECT SEQ4() + 1 AS id FROM TABLE(GENERATOR(ROWCOUNT => 60)))
SELECT id,
       DATEADD(hour, id * 11, '2026-09-01'::TIMESTAMP_NTZ),
       '<delivery id="D' || (1000 + id) || '" supplier="'
           || ARRAY_CONSTRUCT('Sunny Groves','Valley Farms','Hearth and Co','Polar Pantry','Brightwater')[MOD(id, 5)::INT]::VARCHAR
           || '"><dock>' || (1 + MOD(id, 4)) || '</dock>'
           || '<item sku="SKU-' || LPAD((1 + MOD(id * 3, 60))::VARCHAR, 3, '0') || '" qty="' || (10 + MOD(id * 7, 50)) || '" unit_cost="' || (1 + MOD(id, 9)) || '.25"/>'
           || '<item sku="SKU-' || LPAD((1 + MOD(id * 5, 60))::VARCHAR, 3, '0') || '" qty="' || (5 + MOD(id * 11, 40)) || '" unit_cost="' || (2 + MOD(id, 7)) || '.10"/>'
           || '</delivery>'
FROM g;

-- -----------------------------------------------------------------------------
-- RAW.CUSTOMERS_RAW: a messy copy of CUSTOMERS for the data-quality lab
-- duplicates with different email casing, blanks and NULLs, inconsistent regions,
-- and sign-up dates stored as text in mixed formats
-- -----------------------------------------------------------------------------
CREATE OR REPLACE TABLE citrusmart.raw.customers_raw (
    customer_id   VARCHAR,
    full_name     VARCHAR,
    email         VARCHAR,
    region        VARCHAR,
    signup_date   VARCHAR,
    loaded_at     TIMESTAMP_NTZ
) COMMENT = 'Raw CRM export, before cleaning (Lab 06)';

INSERT INTO citrusmart.raw.customers_raw
SELECT customer_id::VARCHAR,
       first_name || ' ' || last_name,
       CASE WHEN MOD(customer_id, 50) = 0 THEN NULL
            WHEN MOD(customer_id, 61) = 0 THEN ''
            ELSE email END,
       CASE MOD(customer_id, 9) WHEN 0 THEN UPPER(region) WHEN 1 THEN LOWER(region) WHEN 2 THEN ' ' || region || ' '
            ELSE region END,
       CASE MOD(customer_id, 7) WHEN 0 THEN TO_VARCHAR(signup_date, 'MM/DD/YYYY')
                                WHEN 1 THEN TO_VARCHAR(signup_date, 'DD-MON-YYYY')
            ELSE TO_VARCHAR(signup_date, 'YYYY-MM-DD') END,
       '2026-10-31 06:00:00'::TIMESTAMP_NTZ
FROM customers;

-- 60 duplicates: re-exported rows with upper-case email and a later load time
INSERT INTO citrusmart.raw.customers_raw
SELECT customer_id::VARCHAR, first_name || ' ' || last_name, UPPER(email), region,
       TO_VARCHAR(signup_date, 'YYYY-MM-DD'), '2026-10-31 07:30:00'::TIMESTAMP_NTZ
FROM customers WHERE MOD(customer_id, 33) = 0;

-- a few unusable sign-up dates
UPDATE citrusmart.raw.customers_raw SET signup_date = 'N/A' WHERE customer_id IN ('17', '404', '1203');

-- -----------------------------------------------------------------------------
-- PARTNER.REGION_WEATHER: simulates a dataset received from a data provider
-- -----------------------------------------------------------------------------
CREATE OR REPLACE TABLE citrusmart.partner.region_weather (
    region        VARCHAR(10),
    weather_date  DATE,
    avg_temp_f    NUMBER(5,1),
    precip_in     NUMBER(4,2)
) COMMENT = 'Daily weather by region (synthetic stand-in for a Marketplace listing)';

INSERT INTO citrusmart.partner.region_weather
WITH d AS (SELECT DATEADD(day, SEQ4(), '2025-01-01'::DATE) AS dt FROM TABLE(GENERATOR(ROWCOUNT => 669))),
     r AS (SELECT column1 AS region, column2 AS offset_f FROM VALUES ('North', -9), ('South', 9), ('East', -2), ('West', 4), ('Central', 0))
SELECT r.region, d.dt,
       ROUND(58 + r.offset_f + 22 * SIN((DAYOFYEAR(d.dt) - 105) / 365 * 2 * PI()) + UNIFORM(-60, 60, HASH(r.region, d.dt, 't')) / 10, 1),
       IFF(UNIFORM(1, 10, HASH(r.region, d.dt, 'r')) <= 3, UNIFORM(1, 150, HASH(r.region, d.dt, 'p')) / 100, 0)
FROM d CROSS JOIN r;

-- -----------------------------------------------------------------------------
-- Descriptions (used in Lab 01 and the reporting lab)
-- -----------------------------------------------------------------------------
COMMENT ON COLUMN orders.order_ts         IS 'When the order was placed (store local time)';
COMMENT ON COLUMN order_items.line_amount IS 'Revenue for the line after discount, USD';
COMMENT ON COLUMN sales.revenue           IS 'Revenue for the line after discount, USD (completed orders only)';
COMMENT ON COLUMN sales.cost              IS 'Quantity x product unit cost, USD';
COMMENT ON COLUMN customers.email         IS 'PII: masked for most roles in Lab 12';

-- -----------------------------------------------------------------------------
-- Check: expected row counts (approximate where marked ~)
-- -----------------------------------------------------------------------------
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers           -- 2,000
UNION ALL SELECT 'products',        COUNT(*) FROM products                        -- 60
UNION ALL SELECT 'price_history',   COUNT(*) FROM price_history                   -- 600
UNION ALL SELECT 'orders',          COUNT(*) FROM orders                          -- ~40,000
UNION ALL SELECT 'order_items',     COUNT(*) FROM order_items                     -- ~120,000
UNION ALL SELECT 'sales',           COUNT(*) FROM sales                           -- ~110,000
UNION ALL SELECT 'daily_revenue',   COUNT(*) FROM daily_revenue                   -- 669
UNION ALL SELECT 'web_events',      COUNT(*) FROM web_events                      -- ~49,000
UNION ALL SELECT 'employees',       COUNT(*) FROM employees                       -- 17
UNION ALL SELECT 'product_reviews', COUNT(*) FROM product_reviews                 -- 400
UNION ALL SELECT 'raw_events',      COUNT(*) FROM raw_events                      -- 500
UNION ALL SELECT 'supplier_feed',   COUNT(*) FROM supplier_feed                   -- 60
UNION ALL SELECT 'customers_raw',   COUNT(*) FROM citrusmart.raw.customers_raw    -- 2,060
UNION ALL SELECT 'region_weather',  COUNT(*) FROM citrusmart.partner.region_weather -- 3,345
ORDER BY table_name;

-- Every order line must have found a price (expect 0)
SELECT COUNT(*) AS lines_without_price FROM order_items WHERE unit_price IS NULL;
