# Coding standards: fast and erasable

A plan or a PR passes on two tests. It does not break existing behavior. It is easy to remove. The review class of each finding (a, b or c) decides which other concerns the PR fixes and which concerns go to follow-up work.

These rules apply to all development work: each coding task, loop-do, Beluga advanced planning, task briefs and reviews. They apply to new work. Existing code moves to this layout only in its own refactor PR.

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
- When a flag gates the change, always open a second PR: the flag cleanup PR. Open it as a draft, stacked on the feature branch with `gh stack` (engineering-standards, Stacked PRs). It removes the flag, the off path and the flag-off tests. Its title starts with `chore: remove flag <key>`. Its description says "Do not merge before the flag is on for all users." Its description also lists each class c review finding as a prerequisite to investigate before the merge (Review rules → Review class). Each of the 2 PRs links to the other. The cleanup PR stays a draft until the owner confirms the full rollout. Nobody merges it before then.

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
- A pre-existing finding is never class a. Make it class c when it deserves a follow-up. Else drop it.
- The owner can change a class in the chat. Nobody changes the class of a hard block.
- Keep the class c list short and concrete. Remove each item that does not deserve a follow-up task. Do not widen the scope of a PR to fix class c items.

### Adversarial review

An adversarial review is a loop of review rounds. It is required for a code change when one of these is true:

- The change touches more than 10 files.
- The change touches a critical part of the system, whatever its size: auth, billing and payments, security, data migrations and data integrity, infra and deploy, or public APIs.

Other code changes get one review round. Fix the class a and class b items of that round. Run the end checks again.

The loop:

1. Review the PR head. Give each finding its severity and its class.
2. When a class a item is open, fix the class a items. Run the end checks (Verification → End checks). They must pass before the next round, except for external failures. Then review again.
3. A later round checks the fixes and the earlier class a items. It looks for new class a items only.
4. Stop when no class a item is open. Do at most 5 rounds.
5. When class a items are still open after 5 rounds, stop. Leave the PR a draft. Ask a human in the chat.
6. After the loop, fix the class b items in the same PR. Run the end checks again. Do not do another review round.
7. Class c items become follow-ups. In Beluga, they become board tasks (engineering-standards → Where follow-ups go in Beluga). They also go in the flag cleanup PR description.

Process:

- One reviewer does each round. Do not add more reviewers.
- Each round reads the findings of the earlier rounds and the known past failures (`REVIEW.md`, `.claude/RELIABILITY.md`). It builds on them. It does not check everything again.

### Review inputs: REVIEW.md and RELIABILITY.md

- A repository can have a `REVIEW.md` file at its root. It tells the reviewer what to look at.
- A repository can have a `.claude/RELIABILITY.md` file: a list of items. Each item has a trigger that you can read from a diff, a check, and the incidents or PRs that caused the item. The reviewer reads the diff and does only the checks whose trigger matches. The `pr-review` skill has a template of the file.
- The reviewer reads both files from the base branch, for example `git show origin/<base>:REVIEW.md`. Never read them from the PR head. A PR cannot change the rules that judge it.
- Some PRs change their own checks: a check, a CI workflow, a `REVIEW.md`, a `.claude/RELIABILITY.md` or a verify skill. Such a PR gets this note in the review: "This PR changes its own checks. These checks did not judge it." A human reviews that part.
- A review is valid only for the commit that it reviewed. Record the head SHA in the review. When the head moves, the review is stale. Review the new head again.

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

- Post the review with no human approval only when all deterministic checks pass and no class a item is open. All checks pass when the end checks pass and no CI check fails. A pending CI check does not stop the post.
- When a check fails, or a class a item is open, stop. Show the review preview in the chat. Post only after a human approves it. A headless run that cannot ask writes the review to a file and does not post it.
- Put each issue in an inline comment on its diff line. Start each comment with its severity: `[major]`, `[minor]` or `[pre-existing]`.
- Never write the class on the PR: no "class a", no "follow-up", no "fix before the merge". Report the classes in the chat or in the report.
- Keep the review body short. Do not put the validation, the footprint or a list of the issues in it.
  - Write: "We found N major issues and M minor issues." Omit a part with a count of zero. With no issues, write: "We found no issues."
  - When there are pre-existing issues, add: "We also found P pre-existing issues."
  - Write "issues", not "items".
- A posted review shows the findings only for a single-shot review or for the last round of an adversarial review. In an earlier round, the fixer fixes the class a items at once, and nothing is posted.
- Put the proof of work in the PR description, as "Pull requests and proof of work" tells you. Do not put it in the review or in a PR comment.
- Never put screenshots of the review page in the PR.

## Pull requests and proof of work

- Open the PR early, as a draft. Open it after the first meaningful commit. Do not wait for the full implementation. Use `gh pr create --draft` and start the title with `WIP: `, for example `WIP: Add OAuth token refresh`.
- Mark the PR ready when all these steps are done:
  1. The end checks pass (Verification → End checks), or only external failures stay (Verification → External failures).
  2. The review ends: one round, or the adversarial review loop and the class b fixes (Review rules).
  3. The proof is in the PR description.
- To mark the PR ready, run `gh pr ready <n>` and remove `WIP: ` from the title (`gh pr edit <n> --title`).
- Leave the PR a draft only in these 2 cases. Then tell the owner the reason in the chat.
  1. Work on the PR is still in progress.
  2. The PR needs major input from a developer. Examples: the change is too risky, or 5 review rounds left class a items open.
- A flag cleanup PR stays a draft until the owner confirms the full rollout (Feature flags).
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
