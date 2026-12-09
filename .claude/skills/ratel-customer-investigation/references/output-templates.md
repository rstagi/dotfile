# Output templates

All files go in `.beluga/scratch/<customer>/` of the working folder. Screenshots go in `.beluga/scratch/<customer>-post/`. `<customer>` is the org slug in lowercase.

## claims-check.md (phase 1)

```markdown
# <Customer>: check of the claims (phase 1, Ratel MCP)

Project <name> `<projectId>`. Window <since> to <until> UTC. Trend <since> to <until>.
Flags: RQL <on|off>, custom monitoring <on|off>.
Base: <runs> runs, <cost>, p50 <s>, p95 <s>, p99 <s>, error share <x>.

| # | Claim | Verdict | Corrected figure | Source |
|---|---|---|---|---|
| A | <claim as written> | Confirmed / Partly true / False / Not checked | <figure, with N and window> | <tool, table, query file> |

## Extra insights
- <fact with number and source>

## MCP gaps seen in phase 1
- <gap>: <what it blocked>
```

Verdicts:

- **Confirmed**: the figure is within about 10% (relative) and the mechanism is right.
- **Partly true**: the mechanism is right but the size, the scope or the cause is wrong. Or one part is true and one part is false. Split such a claim into C and C′.
- **False**: the data contradicts it.
- **Not checked**: no tool could check it. Say why (for example "RQL off", "needs DB"), and what would check it.

## db-check.md (phase 2)

```markdown
# <Customer>: check with the production database (phase 2)

## Database access
<what ran: profile, tunnel method, secret id (not the value), session settings, N SELECTs, scope, durations, closed and deleted>

## Queries
| # | File | Question | Why the MCP could not answer it | Rows | Time |

## Claims after phase 2
| # | Claim | Verdict | Figure | Source (MCP / RQL / DB) |

## Insights only the DB gave
| Insight | Why the MCP could not find it |

## MCP against DB mismatches
- <figure in MCP> against <figure in DB>: <cause>
```

## mcp-improvements.md (phase 3)

```markdown
# MCP improvements from the <customer> investigation

| # | Proposal | Kind (bug / feature) | Evidence (which gap, which insight) | Value | DB load and security risk | Effort | Existing issue or PR |

## Proposed issues and PRs (not opened)
- [ ] <repo>: <title> — <two lines of body, no customer data>
```

## message-draft.md (phase 4)

```markdown
# Draft for <customer> (NOT SENT)

To: <names>. Channel: <Slack channel / email>. Window: <since> to <until>.

<message text>

## Proof
| Point | Link | Screenshot | Source of the figure |
| 1 | [<page name>](<url>) | `.beluga/scratch/<customer>-post/01-<name>.png` | <claims-check / db-check row> |
```
