---
name: machine-setup
description: >-
  Set up a new Mac from the dotfile repository, stage 2 after bootstrap.sh. Run ./install.sh --check,
  install each missing package with ./install.sh <package>, fix each failure, and walk the README
  manual configurations. Ask the user only for a password, a sign-in, a macOS prompt or an App Store
  app. Use this skill when a Beluga chat or the user says "machine-setup", "set up this Mac", "finish
  the setup" or "run the dotfile install".
---

# Machine setup (stage 2)

`bootstrap.sh` (stage 1) installed the command-line tools, Homebrew, this repository in `~/dotfile`, 1Password, Claude Code and Beluga. It wrote the `~/.local/bin/beluga` wrapper, added `~/.local/bin` to PATH in `~/.zprofile` and turned on the Beluga listener for external agents (`beluga mcp on`). It started this chat. Your task is the remaining setup of this Mac.

Work in `~/dotfile`. Run each command from that folder.

## Rules

- Do the work yourself. Ask the user only for the items in "Ask the user". For all other items, do the work and report it.
- Never print a secret. Never write a secret to a file in the repository, to the report or to the chat. Never commit a secret.
- Never run a destructive command. Examples: `rm -rf` on a folder that you did not make, `git reset --hard`, `git push --force`, `brew uninstall`, `sudo rm`, a change to a disk or a partition.
- Do not commit and do not push. When you fix a defect in `install.sh` or in another repository file, keep the change in the working tree. Write the change in the report.
- Write progress to a Beluga report with the `write_report` tool. Update the report after each package and after each checklist item.

## Order of work

1. Run `./install.sh --check`. Read each `missing` line. Write the list to the report.
2. Install each missing package. Run one package at a time: `./install.sh <package>`. Use this order:
   1. The Brewfile entries (`missing brewfile <name>`).
   2. The configured packages (`missing package <name>`), in the order of `--check`. Do not install `claude-config` or `runcat` in this step.
   3. `claude-config` last. It reads the MCP keys from 1Password (account `my.1password.com`, vault "Remote Agents"). Before you start it, run `OP_BIOMETRIC_UNLOCK_ENABLED=true op vault list --account my.1password.com > /dev/null`. This variable turns on the 1Password app integration for op. If that command fails, ask the user to sign in to 1Password (see "Ask the user").
   4. If op reports "No accounts configured", macOS 27 can block the terminal from the data of 1Password. Tell the user to do these steps:
      1. Run `tccutil reset SystemPolicyAppData com.apple.Terminal`. For a different terminal, use the bundle id of that terminal.
      2. Quit the terminal. Open it again.
      3. Run the op command again. Click Allow when macOS asks.

      Another method: in System Settings, search for "Data shared by 1Password". Turn it on for the terminal.
   5. `runcat` after the user installs RunCat Neo or RunCat from the App Store (see "Ask the user"). It adds the custom runner "ratel" to RunCat Neo when it is installed, else to RunCat, and selects it. If the result is `skipped runcat: macOS blocked the write`, tell the user the steps in the reason. RunCat Neo: RunCat Neo > Settings > Custom Runners. RunCat: RunCat > Self-made Runners. Then the user selects the 6 frames in `~/dotfile/assets/runcat/ratel/`.
3. Read the last lines of each install. Each requested package has one line:
   - `ok <package>`: the install of the package succeeded.
   - `skipped <package>: <reason>`: the package needs the user. Do the step in the reason, or ask the user for it.
   - `failed <package>: <reason>`: fix it (see "Fix a failure").
4. Walk the checklist in "Manual configurations".
5. Run `./install.sh --check` again. Each line must be `ok`. Write each remaining `missing` line in the report with its cause.
6. Write the final summary (see "Final summary").

## Fix a failure

1. Read the error output of the install. Find the cause.
2. Fix the cause. Examples: install a missing dependency, fix a path, fix a defect in `install.sh`.
3. Run `./install.sh <package>` again.
4. One fix and one new run is one round. After 3 failed rounds on one package, stop work on that package. Ask the user. Give the package, the last error and the 3 fixes that you tried. Then continue with the other packages.

## Ask the user

Ask the user only for these items. Use one short message for each item. Tell the user the exact action.

1. **A password (sudo).** You cannot type a password. Tell the user the command. Tell the user to run it in a Beluga terminal. Then wait for the user and continue.
2. **A sign-in to an app.** Examples: 1Password, Tailscale (`open -a Tailscale && tailscale login`), Google Cloud (`gcloud auth login --update-adc --enable-gdrive-access && gcloud auth application-default login`), Slack, Granola.
3. **A sign-in to an OAuth MCP server.** There are 8 OAuth servers: `notion`, `granola`, `posthog`, `ratel`, `ratel-admin`, `datadog`, `slack`, `vibeflow`. `slack` is only in Claude Code. Codex gets Slack from the plugin `slack@openai-curated-remote`. When the install warns about this plugin, tell the user to run `codex login`, then run `codex plugin add slack@openai-curated-remote`. `ratel-admin` needs a platform-admin account. Tell the user to sign in to each server:
   - In Claude Code: run `/mcp`, then select each server and sign in.
   - In Codex: run `codex mcp login <name>` for each server.
4. **A macOS prompt.** Examples:
   - Open Anyway: System Settings > Privacy & Security, for an app that macOS blocks.
   - Accessibility: for Rectangle and Raycast.
   - Notifications.
   - Full Disk Access.
5. **An App Store app.** RunCat Neo and RunCat are only in the App Store. Tell the user to install RunCat Neo (or RunCat). Then run `./install.sh runcat`.
6. **Raycast Cloud Sync.** Do not use a script for this item. Tell the user to sign in to Raycast and turn on Cloud Sync: Raycast > Settings > Cloud Sync. Cloud Sync gives the settings, the extensions, the hotkeys, the snippets and the quicklinks of the old Mac.

## Manual configurations

This checklist comes from the "Manual configurations" section of `README.md`. Read that section first. If it has an item that is not in this list, add the item to the report.

| Item | You do | The user does |
|---|---|---|
| `~/.zshrc_ext` | Make sure that `~/.zshrc` sources it. | Copy the file from the old Mac (see "Files from the old Mac"). |
| Raycast hotkey | Nothing. | Remove the Spotlight shortcut `Cmd+Space` in System Settings > Keyboard > Keyboard Shortcuts > Spotlight. Set the Raycast hotkey to `Cmd+Space` in Raycast Settings > General. |
| Raycast Cloud Sync | Nothing. | Sign in to Raycast. Turn on Cloud Sync in Raycast > Settings > Cloud Sync. |
| 1Password SSH agent | Read the `IdentityAgent` line that 1Password shows. Add it to `~/.ssh/config` when the file does not have it. | Turn on the SSH agent in 1Password > Settings > Developer. |
| 1Password browser extension | Nothing. | Set the browser extension to use the 1Password app. |
| Beluga | Remove the quarantine attribute when macOS blocks the app: `xattr -dr com.apple.quarantine /Applications/Beluga.app`. | Click Open Anyway when macOS still blocks the app. |
| BrowserOS neo | Nothing. | Install it by hand. It has no cask. |
| lockin | Nothing. | Install it by hand. |
| RunCat | After the install, run `./install.sh runcat`. | Install RunCat Neo (or RunCat) from the App Store. |
| Login items | Add Raycast, Rectangle and RunCat. Use `osascript -e 'tell application "System Events" to make login item at end with properties {path:"/Applications/<App>.app", hidden:false}'`. Add RunCat after the user installs it. The path of RunCat Neo is `/Applications/RunCatNeo.app`. | Accept the macOS prompt for System Events. |

You can use `defaults write` for a macOS setting when the README asks for that setting. Do not change a setting that the README does not name.

## Files from the old Mac

These files are not in git. Tell the user to copy each file from the old Mac:

- `~/.zshrc_ext`
- `~/.claude/settings.json`
- `~/dotfile/.claude/skills/ratel-customer-investigation/`
- `~/dotfile/.claude/skills/ratel-org-migration/`
- `~/dotfile/.claude/skills/slack-work-log/threads.md`
- `~/dotfile/.claude/skills/private-*/`

## Final summary

End the report and the chat with a short summary in 3 lists:

1. **Done:** each package and each item that you installed or configured.
2. **Skipped:** each item that you did not do, with the reason.
3. **Needs the user:** each action that the user must do, with the exact command or setting.
