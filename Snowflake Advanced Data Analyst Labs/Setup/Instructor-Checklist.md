# DAA-C01 · Instructor checklist

Copyright © 2026 Innovation In Software Corporation. All rights reserved.

## A week before class

- [ ] Ask each student to create a Snowflake trial account (Enterprise Edition, any cloud) and confirm they can switch to ACCOUNTADMIN. Recommend a region where Cortex AI functions are available, or plan to enable cross-region inference (below).
- [ ] Run `Setup/00-Lab-Setup.sql` in your own trial account and work through every lab once (dry run). The labs have been checked against current Snowflake documentation and the portable SQL has been executed in a Snowflake emulator, but they have not yet been run end to end in a live account.

## Dry-run items to confirm in a live account

| Item | Lab | What to check | If it fails |
|---|---|---|---|
| Account grants in Part A of the setup | Setup | Every GRANT succeeds as ACCOUNTADMIN | Run the failing GRANT on its own and check the privilege name for your edition |
| Data metric functions | 06 | Scheduled results appear in `SNOWFLAKE.LOCAL.DATA_QUALITY_MONITORING_RESULTS` within about 15 minutes | Use the ad-hoc DMF calls only |
| Snowpipe on an internal stage | 03 | `ALTER PIPE orders_pipe REFRESH` loads the file within a minute | Show `SYSTEM$PIPE_STATUS` and `COPY_HISTORY`; explain auto-ingest on external stages |
| Search optimization build | 08 | `search_optimization_progress` reaches 100 within the lab | Show the estimate and explain the background build |
| FORECAST, ANOMALY_DETECTION, TOP_INSIGHTS, CLASSIFICATION | 11 | Each model trains on X-Small in a minute or two | Use a Small warehouse for Lab 11 |
| Cortex AI functions | 11 | `AI_SENTIMENT`, `AI_CLASSIFY`, `AI_FILTER`, `AI_AGG`, `AI_COMPLETE('llama3.3-70b', ...)` return results | As ACCOUNTADMIN: `ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';` or change the model name |
| Snowflake Dashboards (preview) | 12 | Create » Dashboard in Workspaces, a filter, `{{ filter('region') }}` in tile SQL | Show chart-ready queries in Workspaces results and explain the dashboard steps |
| Notebooks in Workspaces | 10 (optional) | A notebook starts on the default compute pool | Skip the optional exercise |
| Marketplace "Snowflake Public Data (Free)" | 04 (optional) | Get works as SYSADMIN (IMPORT SHARE granted) | Use `CITRUSMART.PARTNER.REGION_WEATHER` |

## Each morning

- [ ] Day 1: confirm every student has run the setup script (row counts match the README).
- [ ] Day 2: Lab 08 builds a 20-million-row table; ask students to run step 1 at the start of the module so it is ready.
- [ ] Day 3: Lab 11 trains four models; start it promptly after the module.

## After class

- [ ] Students can drop everything with `DROP DATABASE citrusmart; DROP WAREHOUSE analyst_wh;` and, as USERADMIN, `DROP ROLE` for any roles left from Lab 12.
