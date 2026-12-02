# Mock exam · Answer key

Copyright © 2026 Innovation In Software Corporation. All rights reserved.

Score: count correct answers. 23 or more of 30 (about 75%) is a good sign of readiness; the real exam's pass mark is 750 on a 0–1000 scaled score.

| # | Answer | Domain | Why |
|---|---|---|---|
| 1 | B | 1.6 | CONTINUE loads good rows and skips bad ones; VALIDATE(..., JOB_ID => '_last') returns the rejected rows. VALIDATION_MODE never loads, SKIP_FILE drops the whole file, FORCE reloads files already loaded. |
| 2 | C | 1.6 | COPY keeps 64 days of load metadata per table and skips files it has already loaded, unless FORCE = TRUE. |
| 3 | B | 1.5 | Only a committed DML statement that reads the stream advances its offset. SELECT does not; streams record inserts, updates and deletes; they store offsets, not copies of data. |
| 4 | B | 1.2 | ASOF JOIN returns, for each left row, the single closest right row that satisfies MATCH_CONDITION. A plain inequality join returns every earlier price. |
| 5 | C | 1.4 | On standard tables Snowflake enforces only NOT NULL and CHECK constraints. PRIMARY KEY, UNIQUE and FOREIGN KEY are metadata. |
| 6 | B | 2.3 | FLATTEN turns array elements into rows; `value:sku` reads each element. A path on an array without FLATTEN returns NULL. |
| 7 | B | 2.3 | OUTER => TRUE keeps input rows whose array is missing or empty, with NULL element values. |
| 8 | C | 2.2 | TRY_TO_DATE returns NULL instead of failing, so COALESCE can try each format in turn. TO_DATE and CAST fail on bad input. |
| 9 | B | 2.2 | Data metric functions measure quality; attached with a schedule, their results go to SNOWFLAKE.LOCAL.DATA_QUALITY_MONITORING_RESULTS. |
| 10 | B | 2.3 | Time Travel reads the table as it was before the bad statement; INSERT OVERWRITE restores it in place. UNDROP is for dropped objects; Fail-safe is recovery by Snowflake Support only. |
| 11 | A | 2.3 | QUALIFY filters on a window function. Snowflake does not support LIMIT in a correlated subquery. |
| 12 | C | 2.5 | A function on the filtered column hides the range from pruning; a plain range on the column lets Snowflake skip partitions using min/max metadata. |
| 13 | B | 3.1 | A UDTF returns a table and is called with TABLE(...) in FROM. SQL, Python, Java, JavaScript and Scala UDTFs exist. |
| 14 | B | 3.1 | ASYNC starts child jobs concurrently in Snowflake Scripting; AWAIT ALL waits for all of them. |
| 15 | C | 3.1 | Materialized views read one table and allow aggregation, but no joins, window functions or HAVING. |
| 16 | B | 3.2 | A mean above the median points to a right (positive) skew. |
| 17 | B | 3.3 | REGR_SLOPE(y, x) takes the dependent variable first; 12.5 is dollars of revenue per degree. |
| 18 | B | 3.3 | An ordered funnel requires each step to follow the previous one in time, which makes step counts monotonic. |
| 19 | C | 1.7 / 3.3 | TOP_INSIGHTS compares a test and a control period (a BOOLEAN label) and ranks dimension combinations by contribution. |
| 20 | B | 1.7 | A wider prediction interval (closer to 1; default 0.99) makes the expected band wider, so fewer points fall outside it. |
| 21 | B | 3.4 | A forecast is useful only if it beats a simple baseline on held-out data. |
| 22 | C | 1.7 | AI_FILTER returns BOOLEAN per row. AI_COMPLETE returns text, AI_AGG aggregates rows into text, AI_SENTIMENT returns sentiment categories. |
| 23 | B | 4.1 | Tile queries run with the viewer's privileges; a row access policy returns different rows to different roles. |
| 24 | C | 4.1 | A scatter plot shows the relationship between two measures across many entities. |
| 25 | B | 4.1 | A scorecard displays one key number, often with a comparison. |
| 26 | B | 4.1 | Dynamic data masking applies at query time to every query by a role the policy does not exempt. |
| 27 | A, B | 4.1 | A BI connection needs the account identifier (server), credentials and authentication, a role and a warehouse it can use. |
| 28 | B | 4.1 | Live/DirectQuery connections run SQL on every interaction, consuming warehouse credits. |
| 29 | B | 4.2 | A task with a CRON schedule runs SQL automatically; serverless tasks need no warehouse. |
| 30 | B | 4.1 | Snowflake Dashboards reference filters as `{{ filter('name') }}`. Legacy Snowsight dashboards used `:name`. |
