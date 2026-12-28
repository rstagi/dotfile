---
name: loop-do
description: >-
  Do a request from start to end with a short plan in chat. The steps are: read, ask, plan,
  build with an early WIP draft PR, check the plan, run the end checks, add proof, review, mark the
  PR ready and report. It uses no scripts, no plan files and no board. It works in Claude Code and in Codex. Triggers: "loop-do", "just loop it", "run this
  through the loop", "no plan, just do it with the loop". The work can be a fix, a feature, a
  refactor or a document. Do not use it for a question that needs no work product.
argument-hint: "<request>"
---

# Loop Do

> Source of truth for these rules: [`CODING_STANDARDS.md`](../../../CODING_STANDARDS.md). When this skill and that file differ, the file wins. Update the file first.

Do the work yourself, in this chat. Do not call scripts. Do not send notifications. Do not use the Beluga board. Do not write plan or state files.

## 1. Read

1. Read the request.
2. Read the repository instructions: `CLAUDE.md`, `AGENTS.md` and `README.md`.
3. Read only the files that the request names or touches. Do not start a wide search.
4. Find the check commands. Look in the repository instructions, then in the `package.json` scripts, the `Makefile`, the `justfile` or the CI workflow files.
   - The end checks are all the checks that CI runs, run locally, in this order: the build, the type checks, the linters, the full test suite and the other CI checks. Then the repository `verify` skill (`.claude/skills/verify/`). Run the cheap checks first.
   - Never invent a check command.
   - When the repository has no `verify` skill, propose one to the owner in the report (the `verify-template` skill). Until it exists, exercise the change by hand.

## 2. Ask

Ask a question only when one of these unknowns blocks the work:

- You cannot find a check command.
- The request has two meanings that give different results.
- The request asks for an action that is destructive or that you cannot reverse.

Ask all the questions in one batch. Use `AskUserQuestion` when it is available, else plain text. Give a recommended default for each question. For each other unknown, choose a default and write it in the plan. When nothing blocks, ask nothing.

## 3. Plan

Write a short plan in chat. Do not ask the user to approve it. The plan has:

- **Goal.** The request in 1 to 3 sentences.
- **Done when.** 1 to 5 criteria. Each criterion must be testable.
- **Phases.** 1 to 3 phases. Give each phase an imperative title and the files that it touches.
- **Independent.** Mark two phases as independent only when they have no dependency and touch different files.
- **Defaults.** The defaults that you chose in step 2.
- **Review.** One review round, or an adversarial review when the change touches more than 10 files or a critical part (`CODING_STANDARDS.md` → Adversarial review).
- **Flag cleanup PR.** Say if a feature flag gates the change. Then step 8 opens the flag cleanup PR.

## 4. Build

1. Make one branch for the work: `<type>/<outcome-slug>`. Do not work on the default branch.
2. Do each phase. Follow the `engineering-standards` skill. Use TDD for backend, business logic and libraries.
3. Run independent phases in parallel only in Claude Code:
   - Give each independent phase to one subagent in its own worktree.
   - Run at most 3 subagents at one time.
   - Merge each subagent branch into the work branch.
4. In Codex, or when one phase is enough, do the phases in sequence.
5. During the build, run only the targeted tests of each change.
6. After the first meaningful commit, push the branch and open a draft PR: `gh pr create --draft`. Start the title with `WIP: `. Do not wait for the full implementation. Push later commits to the same PR.
7. When a check still fails after 5 fix rounds, stop. Ask a human in the chat. Give the check, its last output and the 5 fixes that you tried.
8. Never skip a flaky test. Never add a sleep or a retry to make it pass. Find the root cause. When you cannot find it, remove the test and write the reason in the commit message and in the PR description.
9. Commit after each phase. Use a short commit message. End it with the trailer `Verified-by: <verify|code-review|pr-review|tests|none>` (`CODING_STANDARDS.md` → Commit stamp). With `none`, add a line `Unverified: <reason>`.

## 5. Check the plan

Check each *Done when* criterion against the code at the head of the branch. Give each criterion one state:

- **met**: give evidence. Evidence is a file and a line, a test name or a command output.
- **partial**: tell what is missing.
- **missing**: tell what is missing.

When you are not sure, use **partial**. Fix each partial or missing criterion. Then check the criteria again.

## 6. End checks and proof

1. Run the end checks on the final tree. Do not wait for CI.
2. Fix each failing check and run the end checks again. Continue only when all checks pass or only external failures stay (`CODING_STANDARDS.md` → External failures). List each external failure in the PR description, with a link to the run that proves it.
3. Make proof of work from the run of the `verify` skill. Proof is a screenshot, a screen recording or a GIF of a real run of the changed behavior. A run of the tests alone is not proof.
4. Never show secrets or real user data in the proof.
5. Push the branch. Put the proof in one `## Proof` section of the PR description.

## 7. Review

1. Run the `pr-review` skill on the PR. Give each finding a severity and a class: a (must fix), b (fix in this PR) or c (follow-up).
2. With one review round: fix the class a and class b items. Run the end checks again.
3. With an adversarial review: fix the class a items, run the end checks and review again. Stop when no class a item is open. Do at most 5 rounds. Each round reads the findings of the earlier rounds. After the loop, fix the class b items and run the end checks again. Do not do another review round.
4. Push the fixes.
5. Post the review with no human approval only when all deterministic checks pass (the end checks pass and no CI check fails) and no class a item is open. Else stop and ask a human in the chat before you post.
6. Never write the class on the PR.

## 8. Mark the PR ready

1. When the end checks pass or only external failures stay, the review ends and the proof is in the PR description, run `gh pr ready <n>`. Remove `WIP: ` from the title with `gh pr edit <n> --title`.
2. Leave the PR a draft when a developer must give major input, for example when the change is too risky or 5 review rounds left class a items open. Tell the owner the reason.
3. When a feature flag gates the change, open the flag cleanup PR as a draft, stacked on the feature branch (`CODING_STANDARDS.md` → Feature flags). List the class c items in its description as prerequisites to investigate before its merge. It stays a draft.
4. Never merge a PR.

## 9. Report

Give a short report in chat:

- the PR link, its state (ready or draft) and the reason when it is a draft,
- the flag cleanup PR link, when there is one,
- the state of each *Done when* criterion,
- the class c findings, each in one line.

## Hard rules

- Never invent a check command.
- Never ask a question that the request, the code or a default answers.
- Run the end checks at the end of the build, not after each phase or commit.
- Never mark a PR ready when a check fails, unless the failure is external (`CODING_STANDARDS.md` → External failures).
- Stop and ask a human when a check still fails after 5 fix rounds and the failure is not external.
- Never force-push. Never merge.
- Each PR opens early as a `WIP: ` draft. The agent marks it ready when step 8 allows it.
