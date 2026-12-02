# SnowPro Advanced: Data Analyst · Mock exam

Copyright © 2026 Innovation In Software Corporation. All rights reserved.

30 questions · 50 minutes · closed book. Mark one answer unless the question says "Select two".
The real exam has 65 questions in 115 minutes (about 1 minute 46 seconds each). This mock uses the same domain weights at a slightly faster pace: 1 minute 40 seconds per question.

| Domain | Weight | Questions |
|---|---|---|
| 1.0 Data Ingestion and Data Preparation | 17% | 1–5 |
| 2.0 Data Transformation and Data Modeling | 23% | 6–12 |
| 3.0 Data Analysis | 32% | 13–22 |
| 4.0 Data Presentation and Data Visualization | 28% | 23–30 |

---

**1.** A COPY INTO statement loads a folder of CSV files. One file has three rows with an invalid date. The team wants every good row loaded and a list of the rejected rows afterwards. What should they use?

- A. `ON_ERROR = ABORT_STATEMENT`, then `VALIDATION_MODE = RETURN_ERRORS`
- B. `ON_ERROR = CONTINUE`, then `SELECT * FROM TABLE(VALIDATE(<table>, JOB_ID => '_last'))`
- C. `ON_ERROR = SKIP_FILE`, then `COPY_HISTORY`
- D. `FORCE = TRUE`, then `LOAD_HISTORY`

**2.** An analyst re-runs yesterday's COPY INTO against the same stage path. No new files have arrived. What happens?

- A. All files load again, duplicating yesterday's rows
- B. The statement fails because the files were already loaded
- C. The files are skipped because load metadata shows they were already loaded
- D. Only files with errors are retried

**3.** Which statement about a stream created on a table is TRUE?

- A. Querying the stream with SELECT advances its offset
- B. A DML statement that consumes the stream inside a committed transaction advances its offset
- C. Streams record only inserts
- D. A stream stores a full copy of the table's changed rows

**4.** You need, for each order, the product price that was in effect at the time of the order. Prices are stored with an effective timestamp. Which construct returns exactly one price row per order line?

- A. `LEFT JOIN price_history ON order_ts >= effective_ts`
- B. `ASOF JOIN price_history MATCH_CONDITION (order_ts >= effective_ts) ON product_id = product_id`
- C. `NATURAL JOIN price_history`
- D. `CROSS JOIN price_history WHERE order_ts = effective_ts`

**5.** A table defines `customer_id` as PRIMARY KEY. An INSERT adds a second row with an existing `customer_id`. What happens?

- A. The INSERT fails with a constraint violation
- B. The existing row is updated
- C. The row is inserted; Snowflake does not enforce PRIMARY KEY constraints
- D. The row is inserted only if the table has RELY set

**6.** A VARIANT column holds `{"items":[{"sku":"A","qty":2},{"sku":"B","qty":1}]}`. Which query returns one row per item with the SKU as text?

- A. `SELECT payload:items.sku::STRING FROM t`
- B. `SELECT f.value:sku::STRING FROM t, LATERAL FLATTEN(INPUT => t.payload:items) f`
- C. `SELECT PARSE_JSON(payload):items[*].sku FROM t`
- D. `SELECT GET(payload, 'items.sku') FROM t`

**7.** Some events in a JSON feed have no `promo` key. Which query keeps those events in the output while flattening `promo.codes`?

- A. `LATERAL FLATTEN(INPUT => payload:promo.codes)`
- B. `LATERAL FLATTEN(INPUT => payload:promo.codes, OUTER => TRUE)`
- C. `LATERAL FLATTEN(INPUT => payload:promo.codes, RECURSIVE => TRUE)`
- D. `LATERAL FLATTEN(INPUT => COALESCE(payload:promo.codes, 0))`

**8.** A raw text column holds dates in three formats and the occasional `N/A`. Which approach converts it without failing?

- A. `TO_DATE(col)`
- B. `CAST(col AS DATE)`
- C. `COALESCE(TRY_TO_DATE(col, 'YYYY-MM-DD'), TRY_TO_DATE(col, 'MM/DD/YYYY'), TRY_TO_DATE(col, 'DD-MON-YYYY'))`
- D. `TO_VARCHAR(col, 'YYYY-MM-DD')`

**9.** A team wants Snowflake to measure the number of NULL emails in a table every hour and record the results for monitoring. What should they use?

- A. A masking policy on the email column
- B. A data metric function such as `SNOWFLAKE.CORE.NULL_COUNT` attached to the table with a `DATA_METRIC_SCHEDULE`
- C. A materialized view that counts NULLs
- D. The result cache

**10.** An UPDATE without a WHERE clause just overwrote a column. The table has default Time Travel retention. What is the quickest way to restore the previous values in place?

- A. `UNDROP TABLE`
- B. `INSERT OVERWRITE INTO t SELECT * FROM t BEFORE (STATEMENT => '<update query id>')`
- C. Restore from Fail-safe
- D. `ALTER TABLE t SWAP WITH t`

**11.** A query must return the top 3 products by revenue in each region. Which is the most direct Snowflake pattern?

- A. `QUALIFY ROW_NUMBER() OVER (PARTITION BY region ORDER BY revenue DESC) <= 3`
- B. `HAVING ROW_NUMBER() <= 3`
- C. `WHERE RANK() OVER (ORDER BY revenue) <= 3`
- D. A correlated subquery with `ORDER BY revenue DESC LIMIT 3` for each region

**12.** A large table is loaded in date order. Queries filter on `sale_ts` but scan almost every micro-partition. The filter is `WHERE TO_CHAR(sale_ts, 'YYYY-MM') = '2026-10'`. What is the best first fix?

- A. Increase the warehouse size
- B. Add search optimization on sale_ts
- C. Rewrite the filter as a range on the column: `sale_ts >= '2026-10-01' AND sale_ts < '2026-11-01'`
- D. Disable the result cache

**13.** Which statement about a SQL UDTF is TRUE?

- A. It returns one scalar value per input row
- B. It returns a set of rows and is called in the FROM clause with `TABLE(...)`
- C. It can only be written in JavaScript
- D. It runs only inside stored procedures

**14.** A stored procedure must run three independent INSERT statements at the same time and finish only when all three are done. What should it use?

- A. Three tasks with the same schedule
- B. `ASYNC (...)` for each INSERT, then `AWAIT ALL`
- C. `EXECUTE IMMEDIATE` three times
- D. A materialized view

**15.** Which can a materialized view contain?

- A. A join between two tables
- B. A window function
- C. An aggregation on a single table
- D. A HAVING clause

**16.** The mean order value is $64 and the median is $61. What does this suggest?

- A. The distribution is left-skewed
- B. The distribution is right-skewed: a few large orders pull the mean up
- C. The data has no outliers
- D. The standard deviation is zero

**17.** A query returns `REGR_SLOPE(revenue, temperature) = 12.5`. What does it mean?

- A. Each extra dollar of revenue raises temperature by 12.5 degrees
- B. Each extra degree is associated with about $12.50 more revenue
- C. The correlation is 12.5
- D. 12.5% of the variance in revenue is explained by temperature

**18.** A funnel counts sessions with a `purchase` event and finds more purchases than checkouts. Some sessions log checkout before cart. What fixes the funnel?

- A. Count DISTINCT event types per session
- B. Require each step's timestamp to be later than the previous step's in the same session
- C. Remove sessions without a purchase
- D. Use APPROX_COUNT_DISTINCT

**19.** October revenue fell. Which ML function compares the two months and ranks the dimension combinations that explain the change?

- A. `SNOWFLAKE.ML.FORECAST`
- B. `SNOWFLAKE.ML.ANOMALY_DETECTION`
- C. `SNOWFLAKE.ML.TOP_INSIGHTS` with `GET_DRIVERS`
- D. `SNOWFLAKE.ML.CLASSIFICATION`

**20.** An anomaly detection model flags too many days. How do you make it flag fewer?

- A. Lower `prediction_interval` in `CONFIG_OBJECT`, for example to 0.90
- B. Raise `prediction_interval` in `CONFIG_OBJECT`, for example to 0.99
- C. Set `LABEL_COLNAME => ''`
- D. Train on fewer days

**21.** A FORECAST model is evaluated on the last 30 days it never saw. Its MAE is 410; a seasonal naive forecast (same weekday last week) has MAE 395. What should the analyst conclude?

- A. Deploy the model: ML models are always better
- B. The model does not beat a simple baseline yet; investigate before using it
- C. MAE cannot compare two methods
- D. Increase prediction_interval to 0.99

**22.** Which Cortex AI function returns TRUE or FALSE for each row, so it can be used in a WHERE clause?

- A. AI_COMPLETE
- B. AI_AGG
- C. AI_FILTER
- D. AI_SENTIMENT

**23.** Two analysts run the same dashboard and see different totals. A row access policy is on the table. What explains it?

- A. The result cache is stale for one of them
- B. Tile queries run with each viewer's role, and the policy returns different rows for different roles
- C. Dashboards always cache the owner's results
- D. The warehouse sizes differ

**24.** Which chart best shows the relationship between number of orders and average order value across 2,000 customers?

- A. Pie chart
- B. Scorecard
- C. Scatter plot
- D. Heatgrid

**25.** Which chart best shows one headline number, such as October revenue against target?

- A. Line chart
- B. Scorecard
- C. Stacked bar chart
- D. Scatter plot

**26.** A masking policy shows full email addresses only to `SYSADMIN`. A user whose current role is `ANALYST` runs `SELECT email FROM customers`. What do they see?

- A. An error
- B. The masked value returned by the policy
- C. NULL for every row, always
- D. The full email, because masking applies only to dashboards

**27.** What does a BI tool need to connect to Snowflake? (Select two)

- A. The account identifier (for example `<org>-<account>.snowflakecomputing.com`)
- B. A warehouse the connecting role can use
- C. The table's clustering key
- D. Snowflake Marketplace access

**28.** A Power BI report uses DirectQuery against Snowflake and is used heavily all day. What should the team monitor?

- A. Storage costs only
- B. Warehouse credits, because every interaction sends a query
- C. Nothing, DirectQuery is free
- D. Fail-safe storage

**29.** A team must refresh a summary table every morning at 06:30 UTC without anyone running it. What is the simplest Snowflake feature for this?

- A. A stream
- B. A task with `SCHEDULE = 'USING CRON 30 6 * * * UTC'`
- C. A secure view
- D. The result cache

**30.** In Snowflake Dashboards (Workspaces), how does a tile's SQL use a dashboard filter named `region`?

- A. `WHERE region = :region`
- B. `WHERE region = {{ filter('region') }}`
- C. `WHERE region = $region`
- D. `WHERE region = @region`
