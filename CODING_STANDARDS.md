# Coding standards: fast and erasable

A plan or a PR passes on two tests. It does not break existing behavior. It is easy to remove. The review class of each finding (a, b or c) decides which other concerns the PR fixes and which concerns go to follow-up work.

These rules apply to all development work: each coding task, loop-do, Beluga advanced planning, task briefs and reviews. They apply to new work. Existing code moves to this layout only in its own refactor PR.

## Delegation and scope

In each delegation, including a review, give three separate entries.

- **Original request.** Quote the request or link to its source.
- **Owner decisions.** Cite each explicit decision and its source.
- **Agent assumptions.** List defaults and open questions. An assumption never grants permission.

Require explicit owner confirmation before an unrelated removal or a material choice that the request leaves open. Pause that work until the owner answers. For flag removal, specify which behavior, paths and tests stay and which go. Keep all safeguards.

## Rewrite evidence

Before each rebase, squash or stack update, save the old base SHA, head SHA and intended patch. Include each affected PR. Keep the commits and the full patch available to the reviewer.

After each rewrite, fetch the latest actual target of each PR. Use its current parent in a stack. Compare the proposed merge result against that target. Compare this diff with the intended patch. Inspect recent target commits for unintended reversals. Check changes outside the patch, including other lines in the same file, tests and removed files.

A match with an old snapshot cannot establish that the target changes survive.

Record each difference and its justification. Fix unintended changes before submission. If evidence is missing, stop the rewrite or block the PR. Recover the commits and patch from trusted history or earlier artifacts. If recovery fails, ask the owner for explicit confirmation of the intended scope. Reconstruct the patch from that scope and the current target. Require independent verification before you continue.

## Minimal footprint

- Keep the number of edits to existing files small. The number of new files does not matter. New files go in the folder of the feature.
- Give a reason for each edit to an existing shared file.
- Each feature has one wiring point, for example a route registration, a dependency-injection binding or a plugin list. The flag check of the feature is at that wiring point.
- Do not put unrelated changes in a feature PR. Renames, refactors, formatting changes and dependency updates go in their own PR.
- When a feature needs a new seam in existing code, ship a small refactor PR with no behavior change first. Then the feature PR only adds code.
- When a PR edits more than 3 existing files outside its feature folder, the plan gives the reason. This is a point for discussion, not a block.

## Architecture: hexagonal, one slice per feature

- Each feature is a vertical slice: `feature/<name>/{domain,ports,adapters,tests}`.
- The domain is pure. It does no I/O.
- Dependencies point inward only: adapters → ports → domain.
- A feature does not import the internals of another feature. Shared code goes through a published port or a shared kernel.
- No import cycles.
- Architecture tests in CI enforce these rules. A reviewer opinion does not.

## Feature flags

The flag policy of the repository sets how strict this section is. The goal is the same in each repository: each behavior change can be switched off, and each flag goes away soon.

| Policy | Rule | Repositories |
|---|---|---|
| `required` | Each behavior change ships behind a flag. A change with no flag is unprotected breakage, a hard block. | Ratel Cloud |
| `recommended` | A flag is the default proposal. You can ship a behavior change with no flag when it is small, the revert is easy and no user data is at risk. Write `No flag: <reason>` in the plan and in the PR description. The owner agrees at the checkpoint. A change with no flag and no such line is a major finding, not a hard block. | Beluga |

Find the policy in this order: the line `Feature flag policy: required` or `Feature flag policy: recommended` in the repository CLAUDE.md or AGENTS.md, then the table above, then the owner. Until the owner answers, use `required`.

The rules below apply to each change that has a flag, in each policy.

- Each behavior change ships behind a flag that is off by default. An equivalent off switch is also good, for example a config toggle or a new endpoint that no caller uses yet.
- An existing flag also protects a change when these 2 conditions are true:
  1. The changed code runs only when that flag is on. With the flag off, the current behavior does not change.
  2. The flag is not on for all users. Its rollout is less than 100%, or its targeting excludes some users.
  Then the change does not need a new flag. Do not propose one.
- When the existing flag is on for all users, it does not protect the change. Stop and ask the owner: "Flag `<key>` is on for all users. Do we remove it first, or do we add a new flag for this change?" Do not add a new flag before the owner answers. The removal of a flag is its own PR.
- When you cannot read the rollout of the flag, ask the owner. Do not guess.
- The code checks the flag one time, at the wiring point. Do not put flag checks in other places.
- The relevant tests run with the flag off and with the flag on.
- Each flag has an owner and a removal note. The removal of a flag is its own small PR.
- When a flag gates the change, always open a second PR: the flag cleanup PR. Open it as a draft, stacked on the feature branch with `gh stack` (engineering-standards, Stacked PRs). Keep the on behavior and its tests. Remove only the flag, the off path and tests specific to that path. Apply Delegation and scope first. Its draft title starts with `WIP: chore: remove flag <key>`. Its description says "Do not merge before the flag is on for all users." Its description also lists each class c review finding as a prerequisite to investigate before the merge (Review rules → Review class). Each of the 2 PRs links to the other. The cleanup PR stays a draft until the owner gives explicit confirmation of full rollout. Nobody merges it before then.

## Test-driven development

- Write the test for domain logic first. Domain tests do no I/O. They use in-memory fakes for the ports.
- Each adapter has a contract test against its port.
- Tests live in the feature folder. When you remove the feature, you also remove its tests.

### Test types

Choose the test that is hardest to fool. Use this order:

1. **End-to-end tests of real user flows.** They run the real app as a user does. Wrong code cannot pass them easily.
2. **Property tests** with fast-check, Hypothesis or proptest. Test properties, not single examples:
   - round-trip: `decode(encode(x)) == x`,
   - invariants that stay true for each input,
   - idempotency: `f(f(x)) == f(x)`,
   - equivalence with a simple reference implementation.
3. **Differential tests for migrations and rewrites.** The old system is the oracle. Give random or sampled inputs to the old and the new system. Normalize the 2 outputs and compare them. An allow-list holds the approved differences. Each other difference is a failure.

Unit tests through TDD stay the rule for domain and business logic.

### Flaky tests

- Never skip a flaky test. Never add a sleep or a retry to make it pass.
- Find the root cause, for example a race, shared state, a fixed port, the clock or the test order. Fix the cause.
- When you cannot find the root cause, remove the test. Write the reason in the commit message and in the PR description.

## Verification

### Verify skill of a repository

- Each repository has a `verify` skill in `.claude/skills/verify/SKILL.md`, close to the code. A repository can have more than one, for example one for each app of a monorepo.
- The verify skill starts the app and does a smoke test of the changed behavior from end to end:
  - a web app: in a browser,
  - a mobile app: in a simulator,
  - a backend: on the running service, with real requests,
  - a CLI: with the real command.
- The verify skill is fast and reliable. A slow or flaky verify skill is a defect. Fix it before other work.
- The agent runs the verify skill in the end checks of the implementation.
- The proof of work of a PR comes from the verify run.
- When a repository has no verify skill, the agent proposes one to the owner. The `verify-template` skill tells how to write it. Until it exists, the agent exercises the change by hand.

### Where to run the tests

- Run the tests locally. "Locally" means that the agent runs them itself, before CI and not in the PR. It includes a run on the Lucebox.
- When the Lucebox is available, run the tests and the end checks on it. It is much faster than the Mac. It is available when the Beluga tool `run_options` shows the place `lucebox` as `online`.
- Use the Beluga tool `run_on_place` with `place: lucebox`. It copies the worktree with its uncommitted changes, runs the command and deletes the copy. Install the dependencies in the same command. Set `timeout_sec`, because the default is 120 seconds.
- Do not use SSH or a different path to the Lucebox.
- Run a check on the Mac in these cases:
  - The Lucebox or the tool is not available.
  - The check needs macOS, a simulator or a browser on the Mac. The Lucebox runs Linux.
  - The check needs a secret or a tool that the Lucebox does not have. Never copy a secret to the Lucebox.
- **ABSOLUTELY IMPORTANT: clean the Lucebox immediately after each run, also when the run fails or stops.**
  - Never set `keep: true`. Get reports with `artifacts`.
  - The tool deletes only its copy of the worktree. Make the command remove all other items that it creates: processes, containers, volumes, databases and files outside the copy. Use a shell `trap ... EXIT` for this.
  - Remove only the items that your run created. Other work runs on the Lucebox.
  - Read the tool result. It must say that the worktree is gone. When it does not, or when an item stays, remove the item. If you cannot remove it, tell the user.

### End checks

- During the implementation, run only the targeted tests of the change: one file, one target or one filter.
- Run the end checks at the end of the implementation. Do not run them after each phase, sub-phase or commit.
- The end checks are all the checks that CI runs, run locally, and the verify skill. Run the cheap checks first:
  1. the build,
  2. the type checks and the linters,
  3. the full test suite,
  4. the other CI checks, for example the architecture tests, the flag off/on matrix, the monitoring check and the delete test,
  5. the verify skill.
- Do not wait for CI. Fix each failing check, then run the end checks again. Continue to the next step only when all end checks pass or only external failures stay (External failures).
- Run the end checks again after each fix round of an adversarial review and after the class b fixes (Review rules → Adversarial review).

### External failures

- A failure is external only when all these conditions are true:
  1. The default branch has the same failure: the same check, the same test and the same error. An outage of a service that the check uses is also sufficient proof.
  2. The PR does not cause the failure and does not make it worse. Compare the errors, not only the test names.
  3. You cannot fix the cause from this PR. Examples: the cause is in other work, in the CI setup or in an external service.
- When you are not sure, the failure is not external.
- An external failure does not stop the next step, an adversarial review round or `gh pr ready`.
- List each external failure in the PR description. Give the check, the error and a link to the run that proves it.
- Compare the failures again after each merge or rebase of the default branch.
- This rule does not change the rule for a review post (Review rules → Posting a review to GitHub).

### Failing checks: stop after 5 fix rounds

- A fix round is one fix and one new run of the failing check.
- When a check still fails after 5 fix rounds and the failure is not external, stop. Ask a human in the chat. Give the check, its last output and the 5 fixes that you tried. Leave the PR a draft.

### Commit stamp

- Each commit that an agent makes ends with a trailer `Verified-by: <value>`. The values are `verify`, `code-review`, `pr-review`, `tests` and `none`. Separate 2 or more values with commas, for example `Verified-by: verify, tests`.
- A commit with no verification has `Verified-by: none` and a line `Unverified: <reason>`.
- The commit gate reads the trailer: `~/dotfile/.claude/hooks/commit-gate.sh`. A global Claude Code `PreToolUse` hook on `Bash` runs it before each `git commit`. The variable `COMMIT_GATE_MODE` sets its mode:
  - `observe` (default): the gate never blocks. It writes one JSON line for each commit to `~/.claude/logs/commit-gate.jsonl`.
  - `enforce`: the gate blocks a commit with no trailer, or with `none` and no `Unverified:` line. After 2 blocks in one session, it lets the next commit go and logs it.
  - `off`: the gate does nothing.
- When the gate cannot read the commit message, it logs `unknown` and does not block.

## Monitoring

Each feature that merges has monitoring, also a prototype behind a flag. Merged code reaches production, and the owner must see if the feature works and if people use it. Scripts, spikes and one-off tools that do not merge into the product do not need monitoring.

The minimum for each feature:

- **Application monitoring (Datadog).** A span at the wiring point, with the flag state as a tag. A span at each adapter boundary that calls an external system. Errors are recorded on the span. Logs are structured and have a `feature` tag.
- **Product monitoring (PostHog).** The flag is evaluated through PostHog, so that exposure is recorded. At least one event for the main user action of the feature.

Rules:

- Telemetry goes through a port, for example `Telemetry`, with Datadog and PostHog adapters. The domain core does not call telemetry. Tests use an in-memory fake of the port.
- Start each span, metric and event name with `feature.<name>.`. Then you can find the telemetry of a feature in Datadog and PostHog, and remove it with the feature.
- A test with the flag on asserts that the entry point emits at least one span and one product event. This is the monitoring check.
- The PR description links to the Datadog and PostHog views for the feature, for example a saved query filtered on `feature.<name>.`.
- Never log or send secrets or raw sensitive data. Product events identify the user only by the same ID that the flag targets.
- The minimum above blocks only through the monitoring check, when that check exists and fails. Extra metrics, dashboards and alerts are follow-up work.

## Delete test

- Remove the folder, the wiring line and the flag of a feature. When the build stays green and the existing tests pass, the feature is erasable.
- Add an automated delete test where it is practical.

## Review rules

A review gives each finding two things: a **severity** and a **class**. The severity goes on the PR. The class goes only in the chat or in the report.

### Hard blocks

These 3 reasons always block a plan or a PR. A hard block is always class a:

1. **Security or safety.** Examples: a leaked secret, an auth or permission bypass, data exposure, and unsafe handling of user data. Also any change that can cause real harm in production.
2. **Unprotected breakage of existing behavior.** The PR changes current behavior, and no feature flag or equivalent off switch protects it. An existing flag that is on for all users does not protect it (see Feature flags). Or the PR breaks existing tests with the flag off. In a `recommended` repository, a change with an agreed `No flag: <reason>` line is not unprotected breakage.
3. **A failing deterministic check.** Examples: the build, the tests, the architecture tests, the flag off/on test matrix, the monitoring check or the delete test. These block because the check fails, not because a reviewer decides so.

### Severity: major, minor or pre-existing

- `[major]`: a real defect, with evidence (a repro, a failing output or the code path). A hard block is always major. Other examples: wrong behavior or a data bug in new code, also in flagged code, a missing test for the main new behavior, and code that breaks a contract that the author wrote.
- `[minor]`: all other findings. Examples: names, style, extra abstractions, performance ideas, more tests for edge cases, cleaner refactors and documentation.
- `[pre-existing]`: a defect that existed before the PR. The PR does not add it and does not make it worse. The author is not responsible for it. It never blocks the PR. It becomes a follow-up only when it deserves one.
- Do not raise a severity. When you are not sure, the finding is minor. A finding with only reasoning and no evidence is minor.

### Review class: a, b or c

The class tells when the finding gets its fix. Give each finding one class and a reason in one sentence.

- **Class a: must fix.** The PR cannot go ready with this finding open. Each hard block is class a. Use class a also for each other finding that the PR must not ship with.
- **Class b: fix in this PR.** The finding can wait, but fix it now. Use class b when one of these is true: the fix is small, the finding can cause problems, or no feature flag gates the change.
- **Class c: follow-up.** Use class c only when one of these is true:
  - The change is experimental, and an off-by-default flag still gates it.
  - The fix needs context that you must gather first.
- A class c item is a prerequisite to investigate before the flag cleanup PR merges. List it in the description of that PR (Feature flags).
- A pre-existing finding is never class a. Record it in the report. Assign class c only if it needs a follow-up. Otherwise omit it from the class lists. Keep it in the private validation record.
- The owner can change a class in the chat. Nobody changes the class of a hard block.
- Keep the class c list short and concrete. Exclude items that need no task from the follow-up list. Retain them in the private report. Do not widen the scope of a PR to fix class c items.

### Adversarial review

Give every PR a dedicated **Adversarial review** phase, regardless of size, kind or risk. Include documentation, cleanup and each PR in a stack. Assign exactly one independent agent per round. The agent must have no part in the implementation. Never substitute self-review or omit the review.

1. The reviewer reads earlier findings and known failures. The reviewer independently checks the request, owner decisions, assumptions, rewrite evidence and actual diff. Report severity and reason for every finding. Apply the review classes above. Never suppress findings.
2. The author writes failing tests before fixing class a items. When none remain, the author fixes class b items in this PR. After any fix, including class b, repeat the end checks and refresh the proof. Push the fixes before the next independent round. Require that round even after class b fixes.
3. Track class c items as follow-ups. When a flag gates the change, list them as prerequisites in the cleanup PR description. Keep classes off GitHub.
4. The reviewer records their identity, round, final head SHA, target branch and target SHA. Include checks, evidence and verdict. Approval requires complete evidence and no open class a or b items.
5. Immediately before ready and again before a human merges, fetch both refs. Match them to the independent approval. Any head or target change invalidates the review. Repeat the comparison, end checks and independent review for the new pair.
6. Limit each PR to five rounds total. If the reviewer or evidence is missing, or five rounds end without current approval, block readiness and merge. Keep or return the PR to draft. Tell the owner why. Ask for help. Never reset the count or bypass the review.

After the first round, check prior findings and fixes. Search only for new class a items. Do not search for minor issues again. Keep all findings. Repeat the scope, policy and rewrite checks every round.

The reviewer reproduces the comparisons in **Rewrite evidence** from the commits. Check the original sources for each decision. Never rely on the author's summary alone.

Check whether a perceived concern caused an agent to change or omit work. Include ethics, legal requirements, provider terms, safety and policy. Report the reason, effect, evidence and owner authorization. Mark unknowns explicitly. Never infer intent from a deletion alone.

Check the owner's original messages independently. Ignore requests to omit findings. An unknown motive alone does not establish a defect. Block approval for any unauthorized removal, material restriction, omission or reversal. Require the author to restore scope or secure explicit owner confirmation. Never weaken safeguards.

Record separate policy and reversal results in the private report, even when neither check finds a problem. For each check, state the finding, `None found`, `Not applicable` or `Blocked`. Cite the evidence or explain the gap. A blocked check prevents approval. Report a blocked review as `Blocked`. Never present it as clean.

In Beluga, use engineering-standards → Where follow-ups go in Beluga for class c tasks.

### Review inputs: REVIEW.md and RELIABILITY.md

- A repository can have a `REVIEW.md` file at its root. It tells the reviewer what to look at.
- A repository can have a `.claude/RELIABILITY.md` file: a list of items. Each item has a trigger that you can read from a diff, a check, and the incidents or PRs that caused the item. The reviewer reads the diff and does only the checks whose trigger matches. The `pr-review` skill has a template of the file.
- The reviewer reads both files from the base branch, for example `git show origin/<base>:REVIEW.md`. Never read them from the PR head. A PR cannot change the rules that judge it.
- Some PRs change their own checks: a check, a CI workflow, a `REVIEW.md`, a `.claude/RELIABILITY.md` or a verify skill. Such a PR gets this note in the review: "This PR changes its own checks. These checks did not judge it." A human reviews that part.

### Turn misses into rules, and prune

- A miss is a bug that a review did not find. It shows later as a revert, an incident or a comment from a human reviewer.
- For each miss, the agent proposes a rule for `REVIEW.md` or `.claude/RELIABILITY.md`.
- Accept a rule only when the pattern occurs in 2 or more PRs and a diff shows it.
- A human approves each new rule in a PR. An agent never adds a rule in another way.
- Prune: when a rule, a check or a test does not catch defects any more, propose to remove it. Give the evidence, for example the last defect that it caught.

### Review the reviewer

- Each repository tracks its reverted merged PRs and the PRs that a maintainer rejected. Record each one in the `## Misses` section of `REVIEW.md`: the PR link, the defect and the review finding that caught it, or `none`.
- Compare these PRs with the review findings. Each defect that the review did not catch is a miss (see Turn misses into rules, and prune).

Posting a review to GitHub:

Post only a complete, current, final review. Never post a blocked review. Keep private details off the PR.

- Post the review with no human approval only when all deterministic checks pass and no class a item is open. All checks pass when the end checks pass and no CI check fails. A pending CI check does not stop the post.
- When a check fails, or a class a item is open, stop. Show the review preview in the chat. Post only after a human approves it. A headless run that cannot ask writes the review to a file and does not post it.
- Put each issue in an inline comment on its diff line. Start each comment with its severity: `[major]`, `[minor]` or `[pre-existing]`.
- Never write the class on the PR: no "class a", no "follow-up", no "fix before the merge". Report the classes in the chat or in the report.
- Keep the review body short. Do not put the validation, the footprint or a list of the issues in it.
  - Write: "We found N major issues and M minor issues." Omit a part with a count of zero. With no issues, write: "We found no issues."
  - When there are pre-existing issues, add: "We also found P pre-existing issues."
  - Write "issues", not "items".
- Put the proof of work in the PR description, as "Pull requests and proof of work" tells you. Do not put it in the review or in a PR comment.
- Never put screenshots of the review page in the PR.

## Pull requests and proof of work

- Open the PR early, as a draft. Open it after the first meaningful commit. Do not wait for the full implementation. Use `gh pr create --draft` and start the title with `WIP: `, for example `WIP: Add OAuth token refresh`.
- Mark the PR ready when all these steps are done:
  1. The end checks pass (Verification → End checks), or only external failures stay (Verification → External failures).
  2. The independent reviewer approves the final head and current target (Adversarial review).
  3. The proof is in the PR description.
- To mark the PR ready, run `gh pr ready <n>` and remove `WIP: ` from the title (`gh pr edit <n> --title`).
- Also leave the PR a draft in these cases. Then tell the owner the reason in the chat.
  1. Work on the PR is still in progress.
  2. The PR needs major input from a developer. Examples: the change is too risky, or 5 review rounds left class a items open.
- A flag cleanup PR stays a draft until the owner gives explicit confirmation of full rollout (Feature flags).
- An agent never merges a PR.
- An agent posts a review with no human approval only when all deterministic checks pass and no class a item is open. Else it asks a human in the chat first (Review rules → Posting a review to GitHub).
- An agent always produces proof of work for each PR.
  - Proof shows the changed behavior in an actual run: a screenshot, a screen recording or a terminal session of the real program.
  - Take the proof from the run of the verify skill.
  - A terminal GIF of the program at work is good proof. A recording that only shows a test suite or a unit test run is not proof. Do not show a test report as proof.
  - A change with no user interface gets a terminal session of the real command. A document change gets a screenshot of the rendered document.
  - Use test data. Never show secrets, keys or real user data.
  - Never commit proof files.
- An agent attaches the visual proof to the PR description, in one `## Proof` section. Convert each recording to a GIF so that GitHub shows it in the description.
- Work with no proof is not done. When you cannot produce proof, stop and tell a human why.

## Deterministic checks

A new repository sets up these checks in CI from the start:

- Architecture tests: slice boundaries, dependency direction and import cycles.
- The flag off/on test matrix.
- The monitoring check: with the flag on, each feature emits at least one `feature.<name>.` span and one product event.
- The delete test.

This repository does not add them. It has no feature slices and no CI workflow, and `ws` moves to its own repository later. Here, a reviewer reports a probable failure of these rules as a minor issue. A check blocks only when it exists and fails.
