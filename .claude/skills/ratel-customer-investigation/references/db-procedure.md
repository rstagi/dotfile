# Production database: access and queries

Read this file in phase 2. The user authorized this access in advance: connect without a question. Afterwards, report exactly what ran and why (`db-check.md` and the "Database access" paragraph).

## Rules

- Only the App production database: RDS `ratel-app-prod`, database `ratel`, AWS account 876108973554, AWS profile `ratel-app-prod`.
- Each session: `default_transaction_read_only=on` and `statement_timeout=60s`. There is no read-only role. The app's own URL is the only login, so these settings are the safety.
- Only `SELECT` (and `WITH … SELECT`, `EXPLAIN` without `ANALYZE`). Each query has `project_id = <the project>` and a time window on `started_at` (or `event_time`, `received_at`). No query reads a different project.
- Never print, log or write the secret. It goes from Secrets Manager into a shell variable in a temporary script, and from there to `psql` through environment variables.
- Never read, list or write `~/.pgpass`, `~/.aws/*` or any credential file directly. Use only the `aws` CLI. A Beluga hook blocks these paths. Do not try a different path to them.
- Do not select whole `attributes` or message content. Select named keys and aggregates. Raw user messages are customer data.
- Keep each query below a few seconds. If a query reaches the timeout, narrow it. Do not raise the timeout.
- Close the tunnel and delete the temporary script at the end, also after a failure.

## 1. Check the AWS session

```sh
aws sts get-caller-identity --profile ratel-app-prod --query Account --output text   # → 876108973554
```

If it fails, the SSO session expired. Stop phase 2 and ask the user to run `aws sso login --profile ratel-app-prod`. Do not run the login yourself.

## 2. Open the tunnel

This is the method of `docs/migration/staging-session.md` in `ratel-platform` (step 4, "Tunnel") and of the function `tunnel` in `scripts/production-session.sh`. Here it has the production names. It is an SSM port-forward through the `app` container of the `ratel-app-prod` ECS task to the RDS endpoint.

Run it as a background Bash command (`run_in_background: true`). It stays open until you stop it.

```sh
export AWS_PROFILE=ratel-app-prod; C=ratel-app-prod; PORT=55534
pg_isready -q -h localhost -p $PORT && { echo "port $PORT is in use"; exit 1; }
H=$(aws rds describe-db-instances --db-instance-identifier $C --query 'DBInstances[0].Endpoint.Address' --output text)
T=$(aws ecs list-tasks --cluster $C --service-name $C --query 'taskArns[0]' --output text)
R=$(aws ecs describe-tasks --cluster $C --tasks $T --query "tasks[0].containers[?name=='app'].runtimeId | [0]" --output text)
exec aws ssm start-session --target "ecs:${C}_${T##*/}_$R" \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters "host=$H,portNumber=5432,localPortNumber=$PORT"
```

Then wait until `pg_isready -h localhost -p 55534` succeeds (Monitor with an until-loop, about 30 s at most).

## 3. Write the temporary query script

Write it outside the scratch folder, for example `Q=$(mktemp -d)/ro-query.sh`. It holds no secret. It reads the secret each time it runs.

```sh
#!/usr/bin/env bash
# ro-query.sh PROJECT_ID SINCE UNTIL < query.sql   — one read-only psql session on the tunnel
set -euo pipefail
set +x
PORT=55534
URL=$(aws --profile ratel-app-prod secretsmanager get-secret-value \
  --secret-id ratel-app/prod/DATABASE_URL --query SecretString --output text)
parts=$(printf '%s' "$URL" | perl -ne 'if (m{^postgres(?:ql)?://([^:@/]+):([^@/]*)@[^/]+/([^?]+)}) {
  print join("\n", map { s/%([0-9A-Fa-f]{2})/chr hex $1/ger } $1, $2, $3), "\n" }')
unset URL
{ IFS= read -r user && IFS= read -r password && IFS= read -r name; } <<<"$parts" || { echo "cannot read the address" >&2; exit 1; }
unset parts
PGPASSWORD=$password PGHOST=localhost PGPORT=$PORT PGUSER=$user PGDATABASE=$name PGSSLMODE=require \
PGOPTIONS='-c default_transaction_read_only=on -c statement_timeout=60s' \
  psql -X -v ON_ERROR_STOP=1 -v p="$1" -v since="$2" -v until="$3" -P pager=off -c '\timing on' -f -
```

The perl line is the same parse as the function `db` in `scripts/production-session.sh`. Run each query file:

```sh
bash "$Q" "$PROJECT" 2026-11-23T00:00:00Z 2026-11-30T00:00:00Z < 10-cut-by-toolcalls.sql | tee .beluga/scratch/<customer>/db/10-cut-by-toolcalls.txt
```

Keep each SQL file and its output in `.beluga/scratch/<customer>/db/`. In SQL, use `:'p'`, `:'since'`, `:'until'`.

## 4. Close

```sh
pkill -f "AWS-StartPortForwardingSessionToRemoteHost.*localPortNumber=55534" || true   # or stop the background task
rm -rf "$(dirname "$Q")"
pg_isready -h localhost -p 55534 || echo "tunnel closed"
```

## Schema notes

The tables are in `ratel-ai/ratel`, `web/src/lib/ingest/otlp/schema.ts`. Read it before a new query.

- `otel_spans`: one row per span. The columns are:
  `project_id`, `trace_id`, `span_id`, `parent_span_id` (null on the root), `name`, `span_class` (`tool`, `llm_call`, `ratel_search`, others), `started_at`, `ended_at`, `duration_ms`, `status_code` (2 = error), `model`, `input_tokens`, `output_tokens`, `cached_tokens`, `reasoning_tokens`, `cost_usd`, `session_id`, `end_user_id`, `attributes` (jsonb), `events` (jsonb), `properties` (jsonb), `service_name`.
- The index `otel_spans_project_started_trace_idx` is on `(project_id, started_at, trace_id)`. Always filter on both.
- `event_metrics`: one row per captured prompt. `tools_by_name` counts the tool calls in the saved prompt. `get_cost_by_tool` reads it.
- `events`: the captured model calls (`finish_reason`, tokens, `cost_usd`).
- Useful attribute keys (check them with recipe 1): `gen_ai.conversation.id`, `gen_ai.response.finish_reasons`, `gen_ai.usage.reasoning_tokens`, `service.version`, `gen_ai.agent.name`.

## Query recipes

Each recipe answers a question that RQL cannot answer: it needs a subquery, a window function, or more than 1,000 rows of a per-run group. Change names to the customer's tools.

1. Attribute keys per span name (what can I filter on?):

```sql
select name, k, count(*) from (
  select name, jsonb_object_keys(attributes) k from otel_spans
  where project_id = :'p' and started_at >= :'since' and started_at < :'until'
    and (parent_span_id is null or span_class = 'llm_call') limit 2000) s
group by 1, 2 order by 1, 2;
```

2. Failure rate per bucket of tool calls per run (aggregate per run first):

```sql
with runs as (
  select trace_id,
         max(duration_ms) filter (where parent_span_id is null) as run_ms,
         count(*) filter (where span_class = 'tool') as tool_calls,
         bool_or(span_class = 'llm_call' and attributes->>'gen_ai.response.finish_reasons' like '%aborted%') as aborted
  from otel_spans
  where project_id = :'p' and started_at >= :'since' and started_at < :'until'
  group by trace_id)
select least(tool_calls, 10) as bucket, count(*) runs,
       count(*) filter (where aborted) as cut,
       round(100.0 * count(*) filter (where aborted) / count(*), 1) as cut_pct
from runs group by 1 order by 1;
```

3. Users who retry after a failure (window function over a conversation):

```sql
with runs as (
  select trace_id, started_at, attributes->>'gen_ai.conversation.id' as conv
  from otel_spans
  where project_id = :'p' and started_at >= :'since' and started_at < :'until' and parent_span_id is null),
bad as (
  select distinct trace_id from otel_spans
  where project_id = :'p' and started_at >= :'since' and started_at < :'until'
    and span_class = 'llm_call' and attributes->>'gen_ai.response.finish_reasons' like '%aborted%'),
seq as (
  select r.*, (b.trace_id is not null) as is_bad,
         lead(started_at) over w as next_at, lead(r.trace_id) over w as next_id
  from runs r left join bad b using (trace_id)
  window w as (partition by conv order by started_at))
select count(*) filter (where is_bad) as bad_runs,
       count(*) filter (where is_bad and next_at < started_at + interval '10 min') as retried_10m,
       percentile_cont(0.5) within group (order by extract(epoch from next_at - started_at))
         filter (where is_bad and next_at < started_at + interval '10 min') as p50_gap_s
from seq;
```

4. Concentration: the top conversations by failures (`group by conv order by count desc limit 10`), and how many conversations have 3 or more.

5. Release check: failure rate per `attributes->>'service.version'` of the root span, per day.

6. Provider stalls: for failed runs with no tool call, compare the time to the first child span or the first span event with normal runs. Inspect the `events` jsonb of a few `llm_call` spans first, to learn its shape.

7. What `get_cost_by_tool` counts: `select sum((tools_by_name->>'<tool>')::int) from event_metrics where project_id = :'p' and event_time >= :'since' and event_time < :'until'`, against `count(*)` of `otel_spans` with `span_class = 'tool'` and that name.

## What to write in db-check.md for each query

| # | File | Question | Why the MCP could not answer it | Rows | Time |
|---|---|---|---|---|---|

Then the "Insight | Why the MCP could not find it" table, and the MCP-against-DB mismatches.
