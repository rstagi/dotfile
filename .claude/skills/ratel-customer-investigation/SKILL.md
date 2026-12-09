---
name: ratel-customer-investigation
description: Investigate the agent of one Ratel customer (an org or a project on app.ratel.sh) with proof, and write a customer message. Checks each claim that a teammate wrote about the agent with the Ratel MCP and RQL. Gives each claim a verdict (Confirmed, Partly true, False or Not checked), the correct figure and its source. Runs read-only queries on the App production database for what the MCP cannot answer. Proposes MCP improvements. Drafts a message that it never sends. Each point of the message has an actionable "so what", a deep link to Explore or a dashboard, and a screenshot. Use when the user says "check these findings on CUSTOMER", "verify what PERSON wrote about ORG's agent", "investigate CUSTOMER", "dig into ORG's traces", "prepare a message for CUSTOMER with proof", "customer update with screenshots", or "/ratel-customer-investigation CUSTOMER". Use it also when the user pastes a list of claims about a customer's agent, even without the word "investigate".
---

# Ratel customer investigation

## Goal

Give the user proof-backed facts about one customer's agent, and a message to the customer that they can send. Every figure has a source. Every point of the message has a "so what", a link and a screenshot.

## Inputs

- `CUSTOMER`: the org slug or name. Optional: the project, if the org has more than one.
- Optional `CLAIMS`: a list of findings that someone wrote about the agent (a Slack message, a doc, a pasted list).
- Optional `WINDOW`: the time window. The default is the last 7 whole UTC days.

If the customer is not clear, ask. Without `CLAIMS`, investigate the agent's health, cost and failure modes, and treat each finding of yours as a claim.

## Authority

- **Ratel MCP**: read-only tools only. Do not call a tool whose description says it changes something.
- **Production database**: the user authorized the access in advance. Connect without a question. Afterwards report exactly what ran and why. Only `SELECT`, read-only session, one project, one window.
- **GitHub**: read issues and PRs. Do not open an issue or a PR. List them for the user.
- **Customer message**: write a draft only. Never send it, post it or schedule it.
- **app.ratel.sh**: read pages only. Do not create or change a dashboard, an alert, a scorer or a setting in the customer's project.

## Outputs

Write to `.beluga/scratch/<customer>/` of the working folder (`<customer>` = the org slug in lowercase):

| File | Phase |
|---|---|
| `claims-check.md` | 1 |
| `db-check.md` and `db/` (each SQL file and its output) | 2 |
| `mcp-improvements.md` | 3 |
| `message-draft.md` and `links.json` (the spec of the Explore links) | 4 |

Screenshots go to `.beluga/scratch/<customer>-post/NN-name.png`. The templates are in `references/output-templates.md`.

## Phase 1: investigate with the Ratel MCP

Read `references/mcp-recipes.md` first.

1. Find the project: `whoami`, `list_projects`, `get_flag_status`. If RQL or custom monitoring is off, ask the user to switch it on for the org. Continue with the other tools while you wait.
2. Set the window: the main window and a trend window, as two UTC instants each. Use the same instants everywhere.
3. Get the base: runs, cost, p50, p95 and p99 duration, error share, weekly volume.
4. For each claim:
   1. Write what the claim says as a measurable statement: a share, a count, a cause.
   2. Measure it with the best tool. Prefer RQL over all rows to samples.
   3. Give a verdict: **Confirmed**, **Partly true**, **False** or **Not checked**. Give the corrected figure with its N and window, and the source (tool, table, query).
   4. If a claim has two parts with different verdicts, split it (C and C′).
5. Look for extra insights: cost split, failure modes that show as OK, trends, concentration. Keep only facts with a number and a source.
6. Write down each MCP gap: a question you could not answer, a wrong or vague figure, a mismatch between two tools.
7. Write `claims-check.md`.

Known pitfalls (details in the reference):

- Custom monitoring and RQL can be off per org. Ask the user to switch them on.
- Run filters (`tool`, `spanName`, `minDurationMs`) match one span, not the whole run.
- `get_cost_by_tool` counts the tool calls in the saved prompt, not the executions.
- Aborted runs (`finish_reasons=["aborted"]`) can show as OK in Agent health.
- RQL has no window functions and no subqueries, and returns at most 1,000 rows.
- `session_id` is often empty. The chat id is often only in `attributes['gen_ai.conversation.id']`.

## Phase 2: investigate further with the production database

Do this phase yourself, with no question first. Read `references/db-procedure.md` and follow it exactly.

1. Choose the questions:
   - Each claim that is "Not checked".
   - Each figure that needs a per-run aggregate, a window function or more than 1,000 rows.
   - Each MCP figure that you do not trust.
2. Check the AWS session (`aws sts get-caller-identity --profile ratel-app-prod`). If it fails, stop this phase and ask the user to sign in. Do not run the login.
3. Open the SSM tunnel through the `ratel-app-prod` ECS task. It is the method of `docs/migration/staging-session.md` in `/Users/rstagi/dev/ratel-ai/ratel-platform`.
4. Write the temporary query script. It reads `ratel-app/prod/DATABASE_URL` from Secrets Manager into a variable, never prints it, and sets `default_transaction_read_only=on` and `statement_timeout=60s` for each session.
5. Run `SELECT` queries only, scoped to the project id and the window. Keep each SQL file and its output in `.beluga/scratch/<customer>/db/`.
6. Close the tunnel and delete the script, also after a failure.
7. Write `db-check.md`. It must have the table **"Insight | Why the MCP could not find it"**, one row for each insight that only the DB gave. It must also have the list of queries with the reason for each, and each MCP-against-DB mismatch.

Never touch `~/.pgpass` or `~/.aws/*` directly. Never put the secret in a file, a log, the scratch folder or a reply.

## Phase 3: propose MCP improvements

1. For each gap of phase 1 and each row of the DB-only table, write one concrete proposal:
   - Kind: **bug** (a figure that is wrong or misleading) or **feature** (a question that no tool can answer).
   - Value: which customer question it answers, and how often that question comes up.
   - Risk: the load on the database (scan size, limits) and the security risk (cross-project data, raw content).
   - Feasibility: where the code is, and the smallest change that works.
2. Before you propose, search for duplicates. The MCP code is in `ratel-ai/ratel` (`web/src/lib/mcp/`), the platform in `ratel-ai/ratel-platform`:
   - `gh issue list --repo ratel-ai/<repo> --state all --search "<keywords>"`
   - `gh pr list --repo ratel-ai/<repo> --state all --search "<keywords>"`
   Write the number of an existing issue or PR in the proposal.
3. Write `mcp-improvements.md`. List each proposed issue or PR as a checkbox for the user. Do not open them. `ratel-ai/ratel` is public: a proposed issue there must have no customer name and no customer data.

## Phase 4: write the customer message with proof

Read `references/app-urls.md` and `references/screenshots.md` first.

1. Choose 3 to 5 points. Choose the facts with the most value for the customer. Do not include a claim that is False or Not checked.
2. For each point, write:
   1. The fact, with a number and the window, in the customer's words (their agent, their tools, their users).
   2. The "so what": a fix to make, or a direction to investigate.
   3. A deep link to the customer's project on app.ratel.sh. Prefer Explore with the RQL of the figure and the exact window. Else use Traces with filters, Agent health or a dashboard.
   4. A screenshot of exactly that page.
3. Build the Explore links with `scripts/explore-url.mjs` from `links.json`. Check each link with `--decode`.
4. Take the screenshots with BrowserOS neo. Wait for the data. Crop away the left rail. Look at each image before you use it.
5. Check each image: only this customer's project, no keys, no secrets, no other customer's data, no end-user personal data.
6. Write `message-draft.md`: the message, then a table of point, link, screenshot and source. Write "NOT SENT" in the title.

Message style:

- Short. Start with a one-line context. End with one clear next step (for example a call with two proposed days).
- Write numbers as the customer can check them on the linked page.
- Do not blame the customer. Do not mention internal tools, the database or other customers.
- A fact can depend on a Ratel bug (for example aborted runs that show as OK). Then say what the customer sees, not the internal cause.

## Stop conditions

Stop and ask the user when:

- The project is not clear, or the org has no data in the window.
- RQL is off and the claims need it (ask to switch it on, then continue).
- The AWS session is not valid.
- A query would need to read a different project, or to write.
- A link shows an error, or a page shows data of a different customer.

## Final answer

Reply in this order:

1. **Verdict table**: # | Claim | Verdict | Corrected figure | Source.
2. **DB-only insights table**: Insight | Why the MCP could not find it.
3. **MCP proposals**: one line each, with kind, value, risk and any existing issue or PR.
4. **Message draft**: the path of `message-draft.md` and of the screenshots folder. Say that the message is not sent.
5. **Database access**: one paragraph. Say the profile, the tunnel method and the secret id (not the value). Say the session settings, the number of queries, why each query ran, the scope and the longest query time. Say that you closed the tunnel and deleted the script.

## References

- `references/mcp-recipes.md`: MCP tools, pitfalls and RQL recipes (phase 1).
- `references/db-procedure.md`: database access, schema notes and SQL recipes (phase 2).
- `references/app-urls.md`: URL recipes for Explore, Traces, Agent health and dashboards (phase 4).
- `references/screenshots.md`: BrowserOS neo capture and privacy checks (phase 4).
- `references/output-templates.md`: the files of each phase.
- `references/worked-example.md`: an anonymized past run.
- `scripts/explore-url.mjs`: builds and decodes Explore links.
- `scripts/crop.py`: crops a full-page screenshot.
