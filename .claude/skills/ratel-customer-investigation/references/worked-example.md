# Worked example (anonymized)

A past run on a customer's chat agent: one model, about 25k runs per week, a 7-day window. The tool names are generic. The figures are rounded or changed. Use the example to calibrate depth and tone. It is not data.

## Phase 1: verdicts

| # | Claim (as a teammate wrote it) | Verdict | Corrected figure | Source |
|---|---|---|---|---|
| A | "Silent failures at a ~45 s cut-off are the biggest problem" | Partly true | The mechanism is real: the model call ends with `finish_reasons=["aborted"]` at 45.0 s, with status OK and no error. Size: about 1.3% of runs (1 in 75), up from about 0.9%. It is the largest failure mode only because explicit errors are near 0. | `run_rql` (traces, events), `get_span` |
| B | "Runs with document tools are about half of the runs and 60% of run time" | Confirmed (≈) | About 46% of runs, about 59% of summed run time | `run_rql` |
| C | "Runs with 5+ tool calls are cut off most of the time" | Partly true | True for one tool (a lookup that runs one call after another: almost all runs with 5+ lookups are cut). False in general: below 4% of all runs with 5+ tool calls are cut. | `run_rql` (first part), DB (second part) |
| D | "Reasoning is 85% of output tokens" | Confirmed | About 85% over all calls. A first 5-span sample said about 92%: a sample is not a total. | `run_rql` |
| E | "A model call only to save a file in 16% of runs" | Confirmed (≈) | About 15% last week, about $40 per week | `run_rql` |
| F | "The save step is co-used with other workflows" | False at run level | About 6% of save runs use a non-file tool. Session level: not checked, because `session_id` was empty on almost all runs. | `run_rql` |

What went wrong in the first pass, and how this skill prevents it:

- RQL was off for the org. Three claims stayed "Not checked" until the user switched it on.
- One tool call used a wider window. Its counts did not match the 7-day counts.
- A filter on `tool` and `minDurationMs` matched single spans and returned 0 runs.

## Phase 2: insights only the database gave

| Insight | Why the MCP could not find it |
|---|---|
| Cut rate per bucket of tool calls over all runs (0 calls: about 5%, 1–3 calls: below 1%, 9+ calls: about 8%) | RQL has no subquery. A per-run group stops at 1,000 rows. |
| About 1 in 6 cut-offs are runs where the model sent no first token in 45 s (provider stalls), spread over many hours | There is no time-to-first-token measure. RQL has no minimum per group by span name. |
| After a cut-off, most users write again within 10 min. About 1 in 4 of those retries is cut again (about 20 times the normal rate). | Needs `lead()` over a conversation. RQL has no window functions. The chat id is only in `gen_ai.conversation.id`. |
| One release version for the whole window: the rise is not a deploy | The MCP does not list attribute keys, so `service.version` was unknown. |
| `get_cost_by_tool` "calls" count the tool calls in the saved prompt, not the executions | The tool does not define "calls". The source table is not exposed. |

Database access in that run:

- AWS profile `ratel-app-prod`, with a valid SSO session.
- An SSM port-forward through the `ratel-app-prod` ECS task.
- A temporary script that read `ratel-app/prod/DATABASE_URL` into a variable.
- A read-only session with a 60 s timeout.
- 7 SELECTs on one project and one window, each below 2 s.
- At the end, the agent closed the tunnel and deleted the script.

## Phase 3: MCP proposals (examples)

| Proposal | Kind | Value | DB load and security |
|---|---|---|---|
| Treat `finish_reason=aborted` as a failure in Agent health and in error rates | Bug | Shows the largest silent failure mode | None |
| Map `gen_ai.conversation.id` to `session_id` at ingest when `session_id` is empty | Feature | Sessions, users, co-usage and retries start to work | Small ingest change |
| Add `countif()` and one level of subquery to RQL | Feature | Per-run buckets without the DB | Medium: needs a cost limit |
| Add a tool that lists attribute keys (sampled, per span name) | Feature | Agents find `service.version` and the chat id | Low with a sample limit |
| Define "calls" in `get_cost_by_tool`, or add the executed calls | Bug | Stops a 2–12× mismatch | None |

## Phase 4: message (shape)

> Hi <first names>! A quick update from our side. We looked at your last 7 days and found some things that are worth your time:
>
> 1. About 1.3% of runs (up from about 0.9%) hit a 45-second limit. The model call is cut off, but the run still shows as OK. About 1 in 6 of these never got a first token, so a shorter first-token timeout with one retry would help. → [Explore: cut-offs last week](<explore link>) (screenshot 01)
> 2. The lookup tool runs one call after another, about 7 s each. Runs with 5 or more lookups are cut off almost every time. If you batch the lookups or run them in parallel, most cut-offs should go away. → [Explore: lookups per run](<explore link>) (screenshot 02)
> 3. …
>
> Do Thursday or Friday work for a 30-minute call?

Each point has four parts: a fact with a number, the "so what" (a fix or a direction), a link to the exact page and a screenshot of that page.
