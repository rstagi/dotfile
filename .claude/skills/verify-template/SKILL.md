---
name: verify-template
description: >-
  Write the `verify` skill of a repository in `.claude/skills/verify/`. That skill starts the app
  and does a smoke test of the changed behavior from end to end. It uses a browser for web, a
  simulator for mobile, the running service for a backend and the real command for a CLI. Use
  this skill when a repository has no verify skill or when the owner asks to add one. Use it also
  when the verify skill is slow or flaky.
---

# Verify template

> Source of truth: [`CODING_STANDARDS.md`](../../../CODING_STANDARDS.md) → Verification. When this skill and that file differ, the file wins.

A verify skill proves that the changed behavior works in the real app. It does not replace the tests. The end checks run the full test suite apart from it. The agent runs the verify skill in the end checks of each implementation. The proof of work of a PR comes from the verify run.

## Rules for the verify skill

- Put it in `.claude/skills/verify/SKILL.md` of the repository, close to the code. A monorepo can have one for each app, for example `apps/web/.claude/skills/verify/SKILL.md`.
- Make it fast. Start only the services that the smoke test needs. Do only the flows that the change touches.
- Make it reliable. It gives the same result on each run. It waits for a condition, never for a fixed time. It uses a free port, test data and a clean state.
- It exercises the change from end to end, as a user does:
  - a web app: open the page in a browser and do the user flow,
  - a mobile app: run the app in a simulator and do the user flow,
  - a backend: start the service and send real requests to the changed endpoint,
  - a CLI: run the real command with real arguments.
- It never runs the full test suite. It never shows secrets or real user data.
- It ends with a clear result: `PASS` or `FAIL`, the steps, and the path of the proof (a screenshot, a GIF or a terminal recording).
- It stops each process that it started.

## How to write it

1. Read the repository instructions (`CLAUDE.md`, `AGENTS.md`, `README.md`) and the scripts (`package.json`, `Makefile`, `justfile`, CI workflows). Find how to build and start the app.
2. Never invent a command. When you cannot find how to start the app, ask the owner.
3. Write the skill with the template below. Fill each `<...>` field.
4. Run the skill one time on the default branch. Then run it a second time. The 2 results must be the same.
5. Open it in its own draft PR. Put the output of the 2 runs in the PR description.

## Template

```markdown
---
name: verify
description: >-
  Start <app> and do a smoke test of the changed behavior from end to end. Run it in the end
  checks of each implementation. Use it also to make the proof of work of a PR.
---

# Verify <app>

## 1. Prepare

- Build: `<build command>`
- Test data: `<seed command or fixture path>`. Never use real user data.

## 2. Start

- Start: `<start command>` on a free port.
- Wait until `<readiness check, for example curl -sf http://localhost:$PORT/health>` passes. Stop after `<N>` seconds and report FAIL.

## 3. Exercise the change

Find the behavior that the change touches (`git diff --name-only origin/<base>...HEAD`). Then do the matching flow:

| Changed area | Flow | Expected result |
|---|---|---|
| `<path or module>` | `<steps: a browser flow, a simulator flow, a request or a command>` | `<what the user sees or what the response holds>` |

When no row matches, do the main flow: `<main flow>`.

## 4. Proof

- Save the proof to `<output folder, not committed>`: a screenshot or a GIF for a UI, a terminal recording for a CLI or a backend.

## 5. Stop and report

- Stop each process that step 2 started.
- Report `PASS` or `FAIL`, each step with its result, and the proof path.
```
