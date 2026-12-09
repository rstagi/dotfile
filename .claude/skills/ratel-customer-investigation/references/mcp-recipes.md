# Ratel MCP: tools, pitfalls and RQL recipes

Read this file in phase 1. The `mcp__ratel__*` tools load on demand. Load the ones you need in one `ToolSearch` call, for example `select:mcp__ratel__whoami,mcp__ratel__list_projects,mcp__ratel__get_flag_status,mcp__ratel__get_agent_health,mcp__ratel__list_traces,mcp__ratel__get_trace,mcp__ratel__get_span,mcp__ratel__get_run_stats,mcp__ratel__list_span_groups,mcp__ratel__get_cost_by_day,mcp__ratel__get_cost_by_tool,mcp__ratel__list_tool_cousage,mcp__ratel__list_tool_transitions,mcp__ratel__describe_rql_schema,mcp__ratel__run_rql,mcp__ratel__query_monitoring`.

## Find the project

1. `whoami`: the credential and its default project.
2. `list_projects`: the projects of the org. Choose the project with the agent the claims are about. A demo project usually has 0 runs.
3. `get_flag_status`: what is on. If RQL or custom monitoring is off, `describe_rql_schema`, `run_rql`, `describe_monitoring_schema` and `query_monitoring` refuse with "forbidden". Then ask the user to switch it on for the org, and continue with the other tools while you wait. Note each claim that needs RQL as "Not checked (RQL off)" until it is on.
4. Find where the data starts and the weekly volume (`get_cost_by_day`, or RQL `count(*)` per `time_bucket('1 week', started_at)`).

## Choose the window

- Main window: the last 7 whole UTC days, from 00:00 Monday or from the day the claims name. Write it as two instants, for example `2026-11-23T00:00:00Z` to `2026-11-30T00:00:00Z`. Use the same instants in every tool, in the DB and in the links.
- Trend window: 2 to 3 weeks before the main window, in weekly buckets.
- A claim with no window: use the main window, and say so.
- Check that the window of each tool call is the window you think. A wider window gave different counts in a past run.

## Which tool for which question

| Question | Tool |
|---|---|
| Cost and tokens (the figures the customer sees) | `get_cost_by_day`, `get_cost_by_tool` |
| Run count, latency percentiles, errors | `get_run_stats`, `list_span_groups`, `list_traces` |
| One run in detail | `get_trace`, `get_span`, `get_trace_conversation` |
| Failure modes, journeys, retries | `get_agent_health`, `get_self_corrections` |
| Tools used together, tool order | `list_tool_cousage`, `list_tool_transitions` |
| Any count, sum, share or bucket | `describe_rql_schema`, then `run_rql` |
| Catalog measures over time | `describe_monitoring_schema`, then `query_monitoring` |

Do not add a total of the span tools to a total of the cost tools. They are two pipelines. Each result names its `source`.

## Known pitfalls

1. **Custom monitoring and RQL can be off for an org.** Ask the user to switch them on. Do not guess the numbers that need them.
2. **Run filters match one span, not the whole run.** `get_run_stats` and `list_traces` filters (`tool`, `spanName`, `minDurationMs`, `maxDurationMs`) keep a run when one span matches. "Runs with tool X and duration ≥ 45 s" and "runs with tool X and tool Y" return 0 or a wrong count. Use `rootName` for the run span, or use RQL on the `traces` table.
3. **`get_cost_by_tool` counts the tool calls in the saved prompt**, not the executions. Its "calls" can be 2 to 12 times lower than the executed tool spans. For executions, count `tool_call` events in RQL or spans with `list_span_groups`.
4. **Aborted runs can show as OK.** A model call that is cut by the customer's own timeout can have `finish_reasons=["aborted"]`, status OK and 0 tokens. Agent health then says "Completed 99.98%", and the error rate is 0. Look for `aborted` in `attributes['gen_ai.response.finish_reasons']`, and for a spike of run durations at one value (for example 45.0 s).
5. **The run summary can show an old answer.** For an aborted run, the "answer" can be the previous message from the history.
6. **RQL has no window functions, no subqueries, no CTE, no CASE and no joins.** A per-run count needs `group by trace_id`. That gives one row per run.
7. **RQL returns at most 1,000 rows.** With a per-run group, the result is cut, often without a clear sign. Check the row count. When it is 1,000, the answer goes to phase 2 (the database).
8. **`rate(cond) * count(*)` is not a whole number.** `having rate(x) * count(*) >= 5` can drop rows because 4.999… < 5. Use a `count(*)` with a `where`, or compare with 4.5.
9. **`session_id` and `user_id` are often empty.** The chat id is often only in `attributes['gen_ai.conversation.id']` of the root span. The sessions and users tables, session-level co-usage and per-user questions are then empty or wrong.
10. **No list of attribute keys.** RQL cannot list the keys of `attributes`. Try the usual keys (below), or find them in phase 2.
11. **Data gaps.** Some days can have null `reasoning_tokens`. Some traces have no root span. Check a weekly share for a day with nulls before you report a trend.
12. **Samples are not totals.** A share from 5 spans (for example reasoning 91%) can differ from the total (85%). Use RQL over all rows, or say "sample of N".
13. **Aborted model calls carry no tokens and no cost.** The provider can still bill the input. Ratel can under-report the cost of these runs.

## RQL recipes

Read `describe_rql_schema` first: the column names can change. Tables: `traces` (one row per run), `events` (model calls and tool calls), `scores`, `sessions`, `users`, `prompts`. Call `run_rql` with `projectId`, `since`, `until` and `text`. The page window is the RQL window, so the same text works in an Explore panel.

```sql
-- Base of the window
select count(*) as runs, sum(duration_ms) as run_ms, sum(cost_usd) as cost_usd,
       p50(duration_ms) as p50_ms, p95(duration_ms) as p95_ms, p99(duration_ms) as p99_ms,
       rate(coalesce(root_error, has_error)) as error_share
from traces

-- Weekly trend of a share
select time_bucket('1 week', started_at) as week, count(*) as runs,
       rate(duration_ms >= 44900) as share_cut
from traces group by week order by week

-- Model calls by status and finish reason
select status, attributes['gen_ai.response.finish_reasons'] as finish_reason, count(*) as calls
from events where type = 'llm_call' group by status, finish_reason order by calls desc

-- Runs that used a tool (whole run): share, time and cost
select count(*) as runs, sum(duration_ms) as run_ms, sum(cost_usd) as cost_usd
from traces where contains(tools, 'tool-a')

-- Executions and time per tool
select name, count(*) as calls, count(distinct trace_id) as runs,
       sum(duration_ms) as total_ms, p50(duration_ms) as p50_ms, p95(duration_ms) as p95_ms
from events where type = 'tool_call' group by name order by total_ms desc

-- Runs with N or more calls of one tool (check the 1,000-row cap)
select trace_id, count(*) as calls from events
where type = 'tool_call' and name = 'execute_tool tool-a'
group by trace_id having count(*) >= 5 order by calls desc limit 1000

-- Reasoning share of output tokens
select sum(reasoning_tokens) as reasoning, sum(output_tokens) as output
from events where type = 'llm_call'
```

Usual attribute keys: `gen_ai.conversation.id`, `gen_ai.response.finish_reasons`, `gen_ai.agent.name`, `gen_ai.request.model`, `gen_ai.usage.reasoning_tokens`, `service.version`.

## Price check

When a claim is about cost, fit the prices: cached input, uncached input and output tokens from `get_cost_by_day`, against the cost of the same window. An exact fit lets you split the cost into input, output and reasoning. Say that it is a fit, not a price list.
