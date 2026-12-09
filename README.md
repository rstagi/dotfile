# Dotfile

## Automatic install (agentic)

On a new Mac, open Terminal and run:
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/rstagi/dotfile/main/bootstrap.sh)"
```

Use `bash -c` as above. `curl … | bash` also works, but then the script must find your terminal for the sign-ins. To pass an option, add `bootstrap <option>` after the closing quote, for example `bash -c "$(curl …)" bootstrap --dry-run`.

The setup has two stages:

1. **`bootstrap.sh`** installs the minimum for an agent: the Xcode command-line tools, Homebrew, this repo in `~/dotfile` (HTTPS clone), 1Password and its CLI, the Claude Code CLI and Beluga. It writes the `~/.local/bin/beluga` CLI wrapper when it is missing and adds `~/.local/bin` to PATH in `~/.zprofile`. Then it adds `~/dotfile` as a Beluga project, turns on the Beluga listener for external agents (`beluga mcp on`, needed by `beluga chat`) and starts a Beluga chat. Each step skips when it is already done, so you can run it again. `bootstrap.sh --dry-run` prints the steps and changes nothing. `--skip-1password` skips the 1Password sign-in.
2. **The [`machine-setup`](.claude/skills/machine-setup/SKILL.md) skill** runs in that chat. The agent runs `./install.sh --check`, installs each missing package with `./install.sh <package>`, fixes the failures, walks the manual configurations below and writes a Beluga report. It asks you only for a password, a sign-in, a macOS prompt or an App Store app.

What you do during stage 1:
- Click Install in the command-line tools dialog.
- Type your Mac password one time (Homebrew).
- Sign in to 1Password and turn on Settings › Developer › "Integrate with 1Password CLI" (optional: the SSH agent). Click Authorize when 1Password asks about the terminal. If the check fails, the script shows the op error and a hint. Press Enter to try again or Ctrl+C to skip.
  - macOS 27: when op reports "No accounts configured", macOS can block the terminal from 1Password's data. Run `tccutil reset SystemPolicyAppData com.apple.Terminal` (or the bundle id of your terminal), quit and reopen the terminal, run the bootstrap again and click Allow when macOS asks. Or search System Settings for "Data shared by 1Password" and turn it on for your terminal. The bootstrap, `install.sh` and `.zshrc` set `OP_BIOMETRIC_UNLOCK_ENABLED=true`, which turns on the app integration for op.
- Sign in to Claude in the browser.
- Click Open Anyway if macOS blocks Beluga, and finish the first run of Beluga.
- Click Allow when Beluga asks to allow "Beluga CLI". Then follow the chat in Beluga.

### Fallback: install.sh

Without Beluga, run the installer directly. With no argument it asks a question for each step:
```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/rstagi/dotfile/main/install.sh)"
```

You can run the installer again. A second run changes no file. Before the installer links a dotfile config (`.gitconfig`, `.zshrc`, `~/.config/nvim`, Claude and Codex config), it moves a different file or folder to a new `<path>.bak.<timestamp>` backup. For other links (`.tmux.conf`), it keeps a different file and prints a warning.

Install one or more packages, list them, or preview an install:
```bash
./install.sh <package> [<package>...]
./install.sh --list
./install.sh --dry-run <package> [<package>...]
./install.sh --check
```

With package arguments, the installer never asks a question. It installs each package, also after a failure, and prints one line per package: `ok <package>`, `skipped <package>: <reason>` (it needs you, for example a sign-in) or `failed <package>: <reason>`. It exits 1 when a package failed.

`--check` is read-only. It prints `ok` or `missing` for each Brewfile entry, configured package, config link, MCP server (Claude Code and Codex) and the 1Password CLI sign-in. It exits 1 when an item is missing.

## What it installs

The full install runs `brew bundle` on the [Brewfile](Brewfile), then the configured packages of `install.sh`.

**Apps (Brewfile casks):** Claude (`claude`), ChatGPT (`chatgpt`), Superhuman (`superhuman`), Granola (`granola`), Grok Bot (`grok-bot`), Google Chrome (`google-chrome`), Rectangle (`rectangle`), Raycast (`raycast`), Ghostty (`ghostty`), Slack (`slack`), App Cleaner (`app-cleaner`), Spotify (`spotify`), Telegram (`telegram`), WhatsApp (`whatsapp`).

**CLI tools (Brewfile):** Codex (`codex` cask), ripgrep, fd, yq, lazygit, uv, pnpm, bun (`oven-sh/bun/bun`), awscli.

**Configured packages (install.sh):**
- `zsh`: zsh, zsh-syntax-highlighting, starship, zoxide and the `.zshrc` link
- `fzf`: key bindings and completion
- `python`: pyenv, pipx, the latest Python 3
- `node`: nvm, the latest Node, yarn
- `gh`: GitHub CLI and its zsh completion
- `rust`: rustup with the stable toolchain
- `terraform`: `hashicorp/tap/terraform`
- `gcloud`: Google Cloud CLI (`gcloud-cli` cask) and login
- `docker`: OrbStack (`orbstack` cask). It supplies docker, docker compose and buildx
- `tmux`: tmux, tpm and `.tmux.conf`
- `neovim`: neovim with the LazyVim config
- `1password`: 1Password and its CLI (`1password`, `1password-cli` casks)
- `tailscale`: Tailscale (`tailscale-app` cask), MagicDNS off
- `claude-code`: Claude Code CLI (official install script)
- `claude-config`: Claude, Codex and Grok agent config, shared skills, and the MCP servers of `MCP_SERVERS` in `install.sh` for Claude Code and Codex. Key servers read their key from 1Password. OAuth servers need a sign-in on each Mac. It also clones the private repo [rstagi/dotfile-private](https://github.com/rstagi/dotfile-private) to `~/dotfile-private` with `gh` (run `gh auth login` first) and links its `skills/<name>` folders to `.claude/skills/<name>` and `data/slack-work-log/threads.md` to `.claude/skills/slack-work-log/threads.md`. A different folder in the way goes to a `<path>.bak.<timestamp>` backup. When gh is missing or not signed in, it prints `skipped private skills: <reason>` and does the rest
- `grok`: Grok Build CLI (official install script)
- `beluga`: Beluga app from the latest [GitHub release](https://github.com/beluga-labs/beluga/releases) (no cask)

The prerequisites (always installed) are in `PREREQUISITE_FORMULAE` of `install.sh`: git, jq, shellcheck, the JetBrains Mono Nerd Font and others.

## Loop Do

Invoke `/loop-do <request>` in Claude or `$loop-do <request>` in Codex. The skill plans the request in chat, does the work, checks the plan against the code, opens one draft PR with proof and reviews it. It uses no scripts.

## Commit gate

Each agent commit ends with a `Verified-by: <verify|code-review|pr-review|tests|none>` trailer (`CODING_STANDARDS.md` → Commit stamp). The hook `.claude/hooks/commit-gate.sh` reads it before each `git commit` of Claude Code. Set `COMMIT_GATE_MODE` to `observe` (default: log only, to `~/.claude/logs/commit-gate.jsonl`), `enforce` (block a commit with no trailer) or `off`. The installer does not wire it. Add it to `~/.claude/settings.json` by hand:

```json
"PreToolUse": [{ "matcher": "Bash", "hooks": [{ "type": "command", "command": "~/dotfile/.claude/hooks/commit-gate.sh", "timeout": 5 }] }]
```

## Manual configurations

There are some packages to be configured manually.

### .zshrc extensions

The `.zshrc` file after the installation checks if a `~/.zshrc_ext` file exists and, if so, it sources it. This is useful to add some custom configurations that are not present in the main file.

### Private skills

The private skills (`ratel-customer-investigation`, `ratel-org-migration`, `private-*`) and the `slack-work-log` thread list are in the private repo [rstagi/dotfile-private](https://github.com/rstagi/dotfile-private). Run `gh auth login` before `./install.sh claude-config`: it clones the repo to `~/dotfile-private` and links the files. Edit them in `~/dotfile-private`, then commit and push there. `./install.sh --check` prints one line for the repo and one line for each private skill.

### Raycast

Replace the Spotlight shortcut with Raycast:
- Remove Spotlight shortcut `CMD + space` from Keyboard Settings > Keyboard Shortcuts > Spotlight
- Set Raycast Hotkey to `CMD + space` in Raycast Settings > General

#### Extensions list
- **Brew**
    - **Search** Hotkey: `Option + B`
- **Clipboard History**
- **Code Stash**
- **Coffee**
- **Color picker**
- **Define Word**
- **Floating Notes**
    - **Toggle Floating Notes Focus** Hotkey: `Option + .`
- **Format JSON**
- **GitHub**
- **Google Search**
- **Google Translate**
- **Google Workspace**
- **My Password** (1password)
- **Navigation**
- **Notion**
- **Search Emoji**
- **Set Audio Device**
- **Show Cheatsheets**
- **Snippets**
- **Speedtest**
- **Window Management**

### 1Password

Login with my account (or accounts) and sync everything. Then, turn on the SSH agent in 1Password > Settings > Developer. 1Password then shows the `IdentityAgent` line to add to the SSH config.

Finally, configure the browser extension to use the 1Password app instead of the web interface.

### Beluga

Beluga is not notarized. The installer removes the quarantine attribute, so the first open works. If macOS still blocks the app, right-click Beluga.app in Applications and select Open, or run `xattr -dr com.apple.quarantine /Applications/Beluga.app`.

### BrowserOS neo

Install BrowserOS neo by hand. It has no cask.

### lockin

Install lockin by hand. It has no cask.

### RunCat

This package needs to be installed manually from the AppStore.

### Launch Apps at startup

Go to `Settings > General > Login items` and set the following apps to start when logging in:
- Raycast
- Rectangle
- RunCat
