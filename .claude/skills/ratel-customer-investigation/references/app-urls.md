# Deep links to app.ratel.sh

Read this file in phase 4, before you write a link into the message.

## Where the routes are

The console of app.ratel.sh is the public repository `ratel-ai/ratel`, folder `web/`. `ratel-platform` deploys it (`public_ref`). `ratel-platform` has only the rail model: `src/identity/ui/navigation-v2.ts`. Read the routes with `git -C /Users/rstagi/dev/ratel-ai/ratel show origin/main:<path>` after `git fetch`. The local checkout can be old.

| What | File in `ratel-ai/ratel` |
|---|---|
| Project routes | `web/src/app/(console)/project/[projectId]/**/page.tsx` |
| Explore page | `web/src/app/(console)/project/[projectId]/explore/page.tsx` |
| Explore panels in the URL | `web/src/lib/views/explore/state.ts` |
| Deflate and base64url | `web/src/lib/synthesis/traces/compact-json.ts` |
| Filter parameters | `web/src/lib/synthesis/traces/v2/filters.ts` |
| Time range parameters | `web/src/lib/synthesis/traces/view.ts` (`resolveTraceRange`, `exactInstants`) |
| Dashboard links | `web/src/lib/views/dashboards/links.ts` |
| Chart rules | `web/src/lib/views/dashboards/widget.ts` (`chartProblem`) |
| Agent health window | `web/src/lib/readings/trace-signals/view.ts` (`parseWindowDays`) |

If a link does not work, read these files again. The format can change.

## Base

`https://app.ratel.sh/project/<projectId>` is the project root. The signed-in user must reach the project. Otherwise the page refuses.

## Time range (Explore, Traces, dashboards)

| Parameters | Meaning |
|---|---|
| `range=7d` (or `14d`, `30d`, `3m`, `12m`) | A preset that ends today. Do not use a preset in a message: the link shows other data tomorrow. |
| `range=custom&from=2026-11-23&to=2026-11-29` | Whole UTC days. `to` is the last day, and the page includes it. |
| `range=exact&from=2026-11-23T00:00:00.000Z&to=2026-11-30T00:00:00.000Z` | Two UTC instants. `to` is not included. Use the same instants as the MCP and DB queries. |

The maximum range is 372 days. Prefer `exact`: the numbers on the page then match the numbers in the message.

## Explore (preferred proof)

`/project/<projectId>/explore?range=exact&from=…&to=…&panels=2.<value>`

- `panels` holds 1 to 4 panels. The value is `2.` and then base64url (no padding) of raw DEFLATE of the JSON array below. Version `1.` is the same JSON without deflate.
- One panel: `{"title": "…", "chart": "table", "query": {"kind": "sql", "text": "<RQL>", "rqlVersion": 1}}`. Leave out `query.version`.
- `chart` for an RQL panel: `line` and `bar` need a time column (`time_bucket(...)`) or, for `bar`, a text column. `number` needs one row with one number column. `table` always works.
- An older build accepted only `chart: "sql"` for RQL panels. If the page says "A metric cannot be drawn as …", build the link again with `"chart": "sql"`.
- When the query string is longer than 3,000 characters, the app writes `panels=hash` and puts the value in the fragment: `…&panels=hash#2.<value>`.
- Filter-bar parameters work on Explore too: `facetModel`, `facetService`, `facetEnvironment`, `facetAgent`, `prop.<name>=<value>`.
- The page runs each RQL panel over the time range of the page. It is the same as `run_rql` with `since`/`until`. Thus copy the exact RQL text of phase 1 into the panel.
- Explore needs RQL. If RQL is off for the org, Explore panels fail. Then use the Traces or Agent health links below.

Build links with the bundled script. Do not build the value by hand:

```sh
node ~/.claude/skills/ratel-customer-investigation/scripts/explore-url.mjs links.json > links.tsv
node ~/.claude/skills/ratel-customer-investigation/scripts/explore-url.mjs --decode "<url>"   # check a link
```

The header of the script shows the spec format.

## Traces

| Page | Path and parameters |
|---|---|
| Sessions (first tab) | `/project/<id>/traces` |
| Turns (one row per run) | `/project/<id>/traces/turns?range=…&from=…&to=…` and the filters below |
| Spans | `/project/<id>/traces/spans?…` (also `groupBy=name|model|tool`) |
| Logs | `/project/<id>/traces/logs` |
| One trace | `/project/<id>/traces/<traceId>`, optional `?span=<spanId>` to open one span |
| Compare | `/project/<id>/traces/compare` |

Turns filters (from `filters.ts`, `view.ts`):

- Run rollup (the whole run): `facetTool`, `facetModel`, `facetService`, `facetEnvironment`, `facetAgent`, `facetServer`, `facetUser`, `facetSession`, `facetTask`, `status=ok|failed`, `minCostUsd`, `minTokens`, `prop.<name>=<value>`, `noProp=<name>`. Repeat a parameter for more values.
- Span scan (one matching span, not the run): `name`, `rootName`, `tool`, `model`, `errorOnly=1`, `minDurationMs`, `maxDurationMs`, `maxTokens`, `maxCostUsd`.
- `conversation=<gen_ai.conversation.id>`: the runs of one chat.

Example: the runs of the window that ran tool `t` and took 44.9 s or more:
`/project/<id>/traces/turns?range=exact&from=2026-11-23T00:00:00.000Z&to=2026-11-30T00:00:00.000Z&facetTool=t&minDurationMs=44900`.
Remember: `minDurationMs` checks one span. Check on the page that the list shows what the message says.

## Agent health

| Page | Path |
|---|---|
| Summary | `/project/<id>/health?days=7` (only `7`, `30` or `90`, and the plan can cut it) |
| Tasks | `/project/<id>/health/tasks`, one task: `/project/<id>/health/tasks/<taskId>` |
| Self-corrections | `/project/<id>/health/self-corrections` |

Agent health has no custom range. Its numbers are for the last N days from today.

## Dashboards and other pages

| Page | Path |
|---|---|
| Overview | `/project/<id>` |
| Dashboards | `/project/<id>/dashboards`, one: `/project/<id>/dashboards/<dashboardId>?range=…&from=…&to=…` and filter parameters |
| Dashboard templates | `/project/<id>/dashboards/templates` |
| Intents | `/project/<id>/intents`, `/intents/flows`, `/intents/map`, `/intents/asks` |
| Fixes | `/project/<id>/improvement/fixes` |
| Quality | `/project/<id>/quality` |
| Catalog | `/project/<id>/catalogs/tools`, `/catalogs/skills` |
| Agents, MCP servers | `/project/<id>/agents`, `/project/<id>/mcp` |
| Alerts | `/project/<id>/alerts` |

Do not create or change a dashboard in the customer's project to make a link. Explore stores nothing, so use Explore.
