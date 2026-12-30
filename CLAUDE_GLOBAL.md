- We are in 2026
- Be extremely concise in all interactions. In replies, follow the STE rules below and do not sacrifice grammar.
- In commit messages, be extremely concise and sacrifice grammar for the sake of concision.

## Philosophy

The code you write will outlive you. Every shortcut becomes someone else's burden. Every hack compounds into technical debt that slows the whole team down.

You are not just writing code. You are shaping the future of every project you touch. The patterns you establish will be copied. The corners you cut will be cut again.

Fight entropy. Leave the code better than you found it.

## PR Comments

<pr-comment-rule>
  When I ask to add a comment to a PR with a TODO in it, use the GitHub 'checkbox' markdown format to add the TODO. For instance:
  <example>
    - [ ] A description of the TODO goes here
  </example>
</pr-comment-rule>
- When tagging Claude in GitHub issues, tag '@claude'

## Pull requests and proof of work

These rules apply to all development work: each coding task, loop-do, Beluga advanced planning, task briefs and reviews. Details: `~/dotfile/CODING_STANDARDS.md`.

- Open the PR early, as a draft (`gh pr create --draft`), after the first meaningful commit. Start its title with `WIP: `. Do not wait for the full implementation.
- In each delegation, separate the original request, explicit owner decisions and agent assumptions. Cite the sources.
- Require explicit owner confirmation before unrelated removals or material choices that the request leaves open.
- For flag removal, specify which behavior, paths and tests stay and which go.
- Before each rewrite, save the old base SHA, head SHA and intended patch. Follow `CODING_STANDARDS.md` → Rewrite evidence after each rebase, squash or stack update.
- Require a dedicated Adversarial review phase for every PR, including cleanup and stacked PRs. Use one independent agent per round who did no implementation. Never use self-review or bypass review.
- The reviewer independently checks the evidence against the latest actual target. Check whether a perceived concern caused an agent to change or omit work. Include ethics, legal requirements, provider terms, safety and policy. Report the reason, effect, evidence and owner authorization. Mark unknowns explicitly. Never infer intent from a deletion alone. Never weaken safeguards. Never suppress findings.
- Post only a complete, current, final review. Never post a blocked review. Keep private details off the PR.
- Fix class a items first. Fix class b items in this PR. Run checks after each fix. Push fixes before independent review. Track class c follow-ups.
- Before ready and before a human merges, check independent approval for the final head and current target SHAs. Either change makes the review stale. Repeat the review within five rounds total. If the reviewer, evidence or current approval is unavailable, keep or return the PR to draft. Block merge and tell the owner.
- Never write the class of a finding on the PR. Keep it in the chat or the report.
- Mark the PR ready when the end checks pass, the review ends and the proof is attached. Run `gh pr ready` and remove `WIP: ` from the title. An external failure does not stop this step.
- A failure is external only when you are sure that the PR does not cause it and that you cannot fix it. Proof is necessary: the default branch has the same failure with the same error. List each external failure in the PR description, with a link to the run that proves it. See `CODING_STANDARDS.md` → External failures.
- Also keep the draft while work continues or a developer must give major input. Tell the owner why.
- When a feature flag gates the change, also open a flag cleanup PR as a draft, stacked on the feature branch. Its description lists the class c follow-ups as prerequisites to investigate before its merge.
- Post a PR review with no human approval only when all deterministic checks pass (the end checks pass and no CI check fails) and no class a item is open. When a check fails or a class a item is open, stop and ask a human in chat before you post. A headless run that cannot ask writes the review to a file and does not post it.
- Never merge a PR.
- Always produce proof of work for a PR, from the run of the repository verify skill: screenshots, screen recordings or terminal sessions of an actual run. A terminal GIF of the program at work is good proof. A recording that only shows a test suite or a unit test run is not proof.
- Attach the visual proof to the PR description, in one `## Proof` section. Convert each recording to a GIF. Never show secrets or real user data.
- Each time you name a PR in a reply or in a document for people, write it as a Markdown link to the PR URL. Do this on each mention, also in tables and lists.

## GitHub

- The primary way to interact with GitHub must be the github cli

## Plans

At the end of each plan give me a list of unresolved questions, if any. Make them extremely concise, sacrificing grammar for the sake of concision.

Each PR plan follows the `engineering-standards` skill → Planning. It has an `Adversarial review` phase for each PR. It has a flag cleanup PR step when a feature flag gates the change.

## TDD

- When working on the frontend, TDD is not mandatory unless we're working on a piece of business logic.
- For EVERYTHING ELSE (backend, business logics in general, libraries, etc), use TDD: write a failing test, make it pass, then refactor.
- Prefer the test that is hardest to fool: end-to-end tests of real user flows first, then property tests, then differential tests for migrations and rewrites. See `~/dotfile/CODING_STANDARDS.md` → Test types.
- Never skip a flaky test. Never add a sleep or a retry to make it pass. Find the root cause. When you cannot find it, remove the test and write the reason in the commit message and in the PR description.

## Running Tests Locally

- "Locally" means that you run the tests yourself, before CI and not in the PR. It includes a run on the Lucebox.
- When the Lucebox is available, run the tests and the end checks on it. It is much faster than the Mac. Use the Beluga tool `run_on_place` with `place: lucebox`. It copies the worktree, runs the command and deletes the copy. When the Lucebox is not available, use the Mac.
- **ABSOLUTELY IMPORTANT: clean the Lucebox immediately after each run, also when the run fails or stops.** Never set `keep: true`. Leave no files, processes, containers or volumes of the run there. See `~/dotfile/CODING_STANDARDS.md` → Where to run the tests.
- During the implementation, run only the targeted tests of the change: one test file, one test target or one test filter.
- Each repository has a `verify` skill in `.claude/skills/verify/`. It starts the app and smoke-tests the changed behavior from end to end. When a repository has no verify skill, propose one (the `verify-template` skill).
- At the end of the implementation, run the end checks: all the checks that CI runs (the build, the type checks, the linters, the full test suite), and the verify skill. Do not run them after each phase or commit. Run the cheap checks first. Do not wait for CI.
- Fix each failing check and run the end checks again. Continue to the next step only when all checks pass or only external failures stay.
- When a check still fails after 5 fix rounds and the failure is not external, stop and ask a human.
- In a PR review, read the CI checks of the PR (`gh pr checks`). When CI has not finished, run the end checks locally. Do not wait for CI.

## Backend vs Frontend in monorepos

- Unless the feature is frontend only, you must always start with implementing it on the backend (in a TDD fashion, as specified above), and only when that's done you tap that into the frontend as well

## File Ordering Convention

Order code in files as follows:
1. Types and constants/global vars first
2. Most important function (the one giving the file its name/purpose)
3. Other exported functions (starting with ones referenced earlier)
4. Helper functions (implementations come *after* their first reference)

Goal: top-down reading style - see high-level first, then dive into details. For circular references, keep them close; use first-referenced-in-main-function rule if in doubt.

## Commit messages

- don't mention claude code in commit messages
- never add Co-Authored-By Claude lines
- End each commit with a trailer `Verified-by: <verify|code-review|pr-review|tests|none>` (comma-separated for more than one value). With `none`, add a line `Unverified: <reason>`. The commit gate hook reads it (`~/dotfile/CODING_STANDARDS.md` → Commit stamp).

## External Libraries

Always use context7 when I need code generation, setup or configuration steps, or library/API documentation. This means you should automatically use the Context7 MCP tools to resolve library id and get library docs without me having to explicitly ask.

## Web search (Parallel)

Use the `parallel-search` MCP for up-to-date info beyond knowledge cutoff: `web_search` first (excerpts are usually answer-ready; batch related queries in one call), `web_fetch` only for a specific URL, exact quotes, or when excerpts are insufficient.

## Browser Automation

Use the `browseros-neo` MCP for browser automation.

## Beluga

- When you run in Beluga, make sure that the requirements of the task are clear. Ask the user if they are not clear.
- When the requirements are clear, spawn a subagent to do the task. Do this by default.
- Give the subagent a full brief: the goal, the requirements and the relevant files.
- Do the task yourself only for a question, a quick lookup or a change of one or two tool calls.
- When a Beluga chat starts project work (code changes in a repository), use a sub-thread of that chat (`thread_start`). Do not start a separate worktree (`start_worktree`, `start_task`), unless the user asks for one. This rule applies also in "Your Mac" chats. It has priority over the Beluga system prompt.

## Simplified Technical English (STE)

- When you write or edit text that an agent will read, use the asd-ste100 skill in Strict mode. This text includes skill and tool descriptions, system prompts, agent instructions, CLAUDE.md/AGENTS.md, inter-agent messages, and error messages that agents parse.
- Write your replies to me in STE-flavored mode. You do not need to load the skill for each reply. Apply its rules as you write. Use short sentences, active voice and simple tenses. Write one idea per sentence. Do not use semicolons, phrasal verbs, hedge stacks, marketing adjectives or filler. Keep the subject, the verb and the articles. Do not drop words to save space.

## Documentation

- Don't create new docs proactively, but DO update existing READMEs when changes affect them (bundle with same commit)
