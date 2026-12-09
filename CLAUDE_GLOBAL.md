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

- Always open a PR as a draft (`gh pr create --draft`). A human marks it ready. Never run `gh pr ready`.
- Post a PR review with no human approval only when all deterministic checks pass: CI is green, and the local checks and the verify skill pass. When a check fails or is pending, or a hard block is open, stop and ask a human in chat before you post. A headless run that cannot ask writes the review to a file and does not post it.
- Never merge a PR.
- Always produce proof of work for a PR, from the run of the repository verify skill: screenshots, screen recordings or terminal sessions of an actual run. A terminal GIF of the program at work is good proof. A recording that only shows a test suite or a unit test run is not proof.
- Attach the visual proof to the PR description, in one `## Proof` section. Convert each recording to a GIF. Never show secrets or real user data.
- Each time you name a PR in a reply or in a document for people, write it as a Markdown link to the PR URL. Do this on each mention, also in tables and lists.

## GitHub

- The primary way to interact with GitHub must be the github cli

## Plans

At the end of each plan give me a list of unresolved questions, if any. Make them extremely concise, sacrificing grammar for the sake of concision.

## TDD

- When working on the frontend, TDD is not mandatory unless we're working on a piece of business logic.
- For EVERYTHING ELSE (backend, business logics in general, libraries, etc), use the tdd skill.
- Prefer the test that is hardest to fool: end-to-end tests of real user flows first, then property tests, then differential tests for migrations and rewrites. See `~/dotfile/CODING_STANDARDS.md` → Test types.
- Never skip a flaky test. Never add a sleep or a retry to make it pass. Find the root cause. When you cannot find it, remove the test and write the reason in the commit message and in the PR description.

## Running Tests Locally

- NEVER run the full test suite locally. The CI checks of the PR run it.
- Run only the targeted tests of the change: one test file, one test target or one test filter.
- Each repository has a `verify` skill in `.claude/skills/verify/`. It starts the app and smoke-tests the changed behavior from end to end. Run it before each commit and before each PR. When a repository has no verify skill, propose one (the `verify-template` skill).
- Before each PR, run the build, the lint, the targeted tests and the verify skill. Run the cheap checks first. Never open a PR when a local check fails.
- When a check still fails after 3 fix rounds, stop and ask a human.
- This rule applies to PR reviews too. Build the project and exercise the changed behavior by hand, but do not run the full test suite again. Read the CI checks of the PR (`gh pr checks`) for the full-suite result.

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

Use `/agent-browser` skill for browser automation. Use `--session <name>` to preserve sessions.

## Beluga

- When you run in Beluga, make sure that the requirements of the task are clear. Ask the user if they are not clear.
- When the requirements are clear, spawn a subagent to do the task. Do this by default.
- Give the subagent a full brief: the goal, the requirements and the relevant files.
- Do the task yourself only for a question, a quick lookup or a change of one or two tool calls.

## Simplified Technical English (STE)

- When you write or edit text that an agent will read, use the asd-ste100 skill in Strict mode. This text includes skill and tool descriptions, system prompts, agent instructions, CLAUDE.md/AGENTS.md, inter-agent messages, and error messages that agents parse.
- Write your replies to me in STE-flavored mode. You do not need to load the skill for each reply. Apply its rules as you write. Use short sentences, active voice and simple tenses. Write one idea per sentence. Do not use semicolons, phrasal verbs, hedge stacks, marketing adjectives or filler. Keep the subject, the verb and the articles. Do not drop words to save space.

## Documentation

- Don't create new docs proactively, but DO update existing READMEs when changes affect them (bundle with same commit)
