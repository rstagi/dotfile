# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Follow `CODING_STANDARDS.md` for plans, code and reviews. A plan or a PR blocks only on security, unprotected breakage of existing behavior, or a failing deterministic check. An external failure does not block (`CODING_STANDARDS.md` → External failures). These hard blocks are always fixed. A PR review labels each finding `[major]`, `[minor]` or `[pre-existing]` on the PR. In the chat, it gives each finding a class: a (must fix), b (fix in this PR) or c (follow-up). A pre-existing finding never blocks. A PR opens early as a `WIP: ` draft. The agent runs all CI checks locally at the end, reviews (an adversarial loop of at most 5 rounds for more than 10 files or a critical area), then marks the PR ready. A flagged change also gets a draft flag cleanup PR.

## Repository Overview

macOS dotfile repo w/ automated dev environment setup. Installs shell config, CLI tools, cloud tooling, and dev environment via homebrew.

## Key Commands

```bash
# New Mac, stage 1: CLT, Homebrew, clone, 1Password, Claude Code, Beluga, then a Beluga chat that runs the machine-setup skill (stage 2)
bash -c "$(curl -fsSL https://raw.githubusercontent.com/rstagi/dotfile/main/bootstrap.sh)"
./bootstrap.sh --dry-run          # print the steps, change nothing
./bootstrap.sh --skip-1password

# Read-only: ok/missing per Brewfile entry, configured package, config link, MCP server, op sign-in. Exit 1 if missing
./install.sh --check

# Full interactive install (fallback): the Brewfile (brew bundle), then each configured package
./install.sh

# Install specific packages. Never prompts. One ok/skipped/failed line per package; a failure does not stop the others; exit 1 if any failed. Only the full install runs brew upgrade.
./install.sh <package1> <package2>

# List available packages (Brewfile entries + configured packages)
./install.sh --list

# Preview install (no changes)
./install.sh --dry-run <packages>

# Lint shell scripts
shellcheck install.sh bootstrap.sh install-agent-skills.sh

# Check which Brewfile entries are missing (read-only)
brew bundle check --file=Brewfile --verbose

# Installer and bootstrap tests (sandbox HOME, fake brew/curl/op/claude/beluga; install nothing)
zsh tests/bootstrap.test.sh
zsh tests/install-packages.test.sh

# All shell suites
zsh tests/run.sh

# visual-explainer graph + page + walkthrough logic (schemas, relation ids, layout, escaping, narration v3, screenshots)
zsh tests/visual-explainer.test.sh
```

## Architecture

```
bootstrap.sh            Stage 1 for a new Mac (curl | bash): CLT, Homebrew, clone, 1Password, Claude Code, Beluga, setup chat
.claude/skills/machine-setup/ Stage 2: the Beluga agent runs install.sh --check, installs the missing packages, fixes failures, asks the user only for passwords, sign-ins, macOS prompts
assets/runcat/ratel/    Custom RunCat runner "ratel": 6 frames + runner.json. `./install.sh runcat` adds it to the RunCat container (App Store app)
install.sh              Main installer: configured packages (zsh, gh, terraform, gcloud, OrbStack, Claude config, Beluga, ...), dependency resolution
Brewfile                Plain apps and CLI tools. Full install runs `brew bundle`; `./install.sh <name>` installs one entry
install-agent-skills.sh Shares loop-do, pr-review, asd-ste100 + visual-explainer + engineering-standards + verify-template skills across Claude Code, Codex, and Ratel Local
.claude/skills/visual-explainer/ Props JSON → concept graph (graph.mjs: nodes, edges, fixed layout) → one self-contained surfable HTML page (plan|ship), zero-dep render.mjs + schemas. Narration JSON (one commentary text per report section) → report walkthrough that spotlights each section (template/walkthrough.js)
.claude/skills/loop-do/ Pure skill, no scripts: read → ask → plan in chat → build (≤3 parallel worktree subagents in Claude Code, early WIP draft PR) → Done-when check → end checks (all CI checks locally) + proof → pr-review (1 round, or ≤5 adversarial rounds with a/b/c classes) → gh pr ready → flag cleanup PR when flagged → report
.claude/skills/engineering-standards/ One-file rules for plan, execution and review (hard blocks, a/b/c review classes, coding standards, TDD, end checks, adversarial review, ready rule, human gates). Point a planner (for example Beluga advanced planning) at it. CODING_STANDARDS.md wins on conflict
.claude/skills/verify-template/ How to write a repo's `.claude/skills/verify/` skill (start the app, smoke-test the change end to end)
.claude/hooks/commit-gate.sh Global PreToolUse hook on Bash: reads the `Verified-by:` trailer of each `git commit`. COMMIT_GATE_MODE=off|observe (default)|enforce. Logs to ~/.claude/logs/commit-gate.jsonl. Wired by hand in ~/.claude/settings.json
.zshrc                  Main shell config, sources extensions
.zshrc_*_ext            Modular configs (git, python, node, terraform, docker, gcloud, vim, claude)
~/.zshrc_ext            User's local overrides (created by install.sh, not in repo)
```

**Extension system:** install.sh adds each `source ~/dotfile/.zshrc_<tool>_ext` line to `~/.zshrc_ext` with `append_line`. `append_line` skips a line that is already in the file. Main `.zshrc` sources that file if it exists.

**Idempotent install:** a second run of an install step changes no file. Links use `link_file` (keeps a different file and prints a warning) or `replace_with_link` (moves a different file to a new backup first). Each backup gets a unique `<path>.bak.<timestamp>` name. `tests/install-packages.test.sh` runs each package two times and compares the sandbox HOME.

**Dependency resolution:** `claude-config` installs `claude-code` first.

**Brewfile:** each `brew`/`cask` line is a package. Its name is the last part of the brew name (`oven-sh/bun/bun` → `bun`). Add a plain app or CLI tool there. Add an `install_<name>` step in install.sh only when the tool needs configuration.

**Visual explainers:** `.claude/skills/visual-explainer` renders one HTML page from a props JSON file: a concept graph to explore (pan/zoom, detail panel, `#node=<id>` deep links, search, kind filters, outline, tour). The agent writes only the props (optional relation fields add edges). `render.mjs` checks them against `schema/<plan|ship>.schema.json` and the relation ids, builds the graph and its fixed layout (`graph.mjs`), escapes all text, and fills the fixed template. Mode `ship` runs in `pr-review` Step 4. Each `ship` hand-test command needs a `path:line` code reference. The agent writes `narration.json` (v3: one commentary text for each report section) beside the props. `render.mjs --narration` checks it and adds a walkthrough to the report: it dims the page, puts a spotlight on one section at a time and shows the commentary in a card (`#walkthrough` or `#walkthrough-<n>` opens it). There is no video.

## Git Aliases (from .zshrc_git_ext)

| Alias | Cmd |
|-------|-----|
| `gst` | status |
| `gac` | add --patch + commit |
| `gaac` | add . + commit -a |
| `gsw` | switch |
| `gswc` | switch --create |
| `gpsu` | push --set-upstream origin |
| `gpf` | push --force-with-lease |
| `gpr()` | push + open PR in browser |
| `gsq` | squash to parent branch |
| `gremreb` | fetch + rebase on parent |
| `gbparent` | detect parent branch |
