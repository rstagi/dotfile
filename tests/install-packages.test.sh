#!/bin/zsh
# Check installer steps with a private HOME and fake external commands. The test installs nothing.
# Each configure step runs two times. The second run must not change the sandbox HOME.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
TMP="$(mktemp -d /tmp/install-packages.XXXXXX)"
TMP="${TMP:A}"
trap 'rm -rf "$TMP"' EXIT

# Only system tools and the fakes are on PATH. A host brew, git or rustup must not replace them.
SYSTEM_PATH=/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p "$TMP/fake" "$TMP/home/dotfile"
print -r -- "# dotfile tmux config" > "$TMP/home/dotfile/.tmux.conf"
# The fake brew reads installed formulae from $HOME/brew.installed and logs each call.
cat > "$TMP/fake/brew" <<'EOF'
#!/bin/sh
printf '%s|%s\n' "$*" "${HOMEBREW_NO_INSTALL_UPGRADE:-}" >> "$HOME/brew.calls"
case "$1" in
  list) cat "$HOME/brew.installed" 2>/dev/null ;;
  --prefix) printf '%s\n' "$HOME/brew/$2" ;;
  install)
    # A formula in $HOME/brew.fail fails to install.
    for formula in "$@"; do
      grep -qxF -- "$formula" "$HOME/brew.fail" 2>/dev/null && exit 1
    done
    for formula in "$@"; do
      if [ "$formula" = rustup ]; then
        mkdir -p "$HOME/brew/rustup/bin"
        printf '#!/bin/sh\nprintf "%%s\\n" "brew-rustup $*" >> "$HOME/rustup.calls"\n' > "$HOME/brew/rustup/bin/rustup"
        chmod +x "$HOME/brew/rustup/bin/rustup"
      fi
    done
    # Record each installed name, as "brew list" prints it.
    for formula in "$@"; do
      case "$formula" in install|-*) ;; *) grep -qxF -- "${formula##*/}" "$HOME/brew.installed" 2>/dev/null || printf '%s\n' "${formula##*/}" >> "$HOME/brew.installed" ;; esac
    done ;;
esac
exit 0
EOF
cat > "$TMP/fake/git" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/git.calls"
[ "$1" = clone ] && mkdir -p "$3"
exit 0
EOF
chmod +x "$TMP/fake/brew" "$TMP/fake/git"
# Each fake below only logs its arguments. Host chsh, curl, hdiutil and xattr change the user session or the system.
for name in chsh curl hdiutil xattr node npm nvm pyenv terraform gcloud gh codex; do
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$HOME/%s.calls"\n' "$name" > "$TMP/fake/$name"
  chmod +x "$TMP/fake/$name"
done
# The fake claude keeps its MCP server names in $HOME/claude.mcp. "mcp get" fails for a missing name.
cat > "$TMP/fake/claude" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/claude.calls"
if [ "$1" = mcp ] && [ "$2" = get ]; then
  grep -qxF "$3" "$HOME/claude.mcp" 2>/dev/null
  exit
fi
if [ "$1" = mcp ] && [ "$2" = add ]; then
  shift 2
  while [ $# -gt 0 ]; do
    case "$1" in
      --scope|--transport|--header|--client-id|--callback-port) shift 2 ;;
      *) printf '%s\n' "$1" >> "$HOME/claude.mcp"; break ;;
    esac
  done
fi
exit 0
EOF
# The fake op prints SECRET-<item> for "op read op://Remote Agents/<item>/credential".
# It fails for each item in $HOME/op.missing. Its log has no key.
cat > "$TMP/fake/op" <<'EOF'
#!/bin/sh
# "op vault list" succeeds when $HOME/op.signedin exists. It prints a vault name, not a key.
if [ "$1" = vault ]; then
  printf 'vault %s\n' "$*" >> "$HOME/op.calls"
  [ -f "$HOME/op.signedin" ] && echo "Remote Agents"
  [ -f "$HOME/op.signedin" ]
  exit
fi
printf 'OP_BIOMETRIC_UNLOCK_ENABLED=%s\n' "${OP_BIOMETRIC_UNLOCK_ENABLED:-unset}" >> "$HOME/op.env"
# As on a Mac with two 1Password accounts, "op read" fails without "--account my.1password.com".
[ "$2" = --account ] && [ "$3" = my.1password.com ] || exit 1
item="$(printf '%s' "$4" | sed 's#^op://Remote Agents/##; s#/credential$##; s# #-#g')"
printf '%s %s\n' "$1" "$item" >> "$HOME/op.calls"
grep -qxF "$item" "$HOME/op.missing" 2>/dev/null && exit 1
printf 'SECRET-%s\n' "$item"
EOF
chmod +x "$TMP/fake/claude" "$TMP/fake/op"
# Stop the test when a host command comes before its fake on PATH.
# The fake defaults keeps the value of "<domain> <key>" in $HOME/defaults.<domain>.<key>. The fake pgrep finds no process.
cat > "$TMP/fake/defaults" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/defaults.calls"
case "$1" in
  read) cat "$HOME/defaults.$2.$3" 2>/dev/null ;;
  write) printf '%s\n' "$4" > "$HOME/defaults.$2.$3" ;;
esac
EOF
for name in osascript open; do
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$HOME/%s.calls"\n' "$name" > "$TMP/fake/$name"
done
printf '#!/bin/sh\nexit 1\n' > "$TMP/fake/pgrep"
chmod +x "$TMP/fake/defaults" "$TMP/fake/osascript" "$TMP/fake/open" "$TMP/fake/pgrep"
for name in chsh curl hdiutil xattr op claude codex defaults osascript open pgrep; do
  found="$(env -i PATH="$TMP/fake:$SYSTEM_PATH" /bin/bash -c "command -v $name")"
  [[ "$found" == "$TMP/fake/$name" ]] || { print -u2 "The fake $name must be first on PATH. Found: $found"; exit 1; }
done
SHARED_SKILLS=(${(f)"$(sed -n '/^SHARED_SKILLS=(/,/^)/p' "$ROOT/install-agent-skills.sh" | sed '1d;$d' | tr -d ' ')"})
DEFINITIONS="$(sed '$d' "$ROOT/install.sh")"
[[ "$(tail -1 "$ROOT/install.sh")" == 'main "$@"' ]] || { print -u2 "install.sh must end with main \"\$@\"."; exit 1; }

# run_installer <interactive> <shell code> — run install.sh functions in bash. Sets ERR and RC.
run_installer() {
  local script="$DEFINITIONS"$'\n'"INTERACTIVE_MODE=$1"$'\n'"$2"
  env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" RUNCAT_APP="$TMP/home/Applications/RunCat.app" RUNCAT_NEO_APP="$TMP/home/Applications/RunCatNeo.app" /bin/bash -c "$script" \
    > "$TMP/out" 2> "$TMP/err" < /dev/null
  RC=$?
  ERR="$(<"$TMP/err")"
}
calls() { cat "$TMP/home/$1.calls" 2>/dev/null; }
reset_calls() { rm -f "$TMP/home"/*.calls(N); }

# reset_home — make a new sandbox HOME. Its dotfile folder has each file that a configure step uses.
reset_home() {
  local home="$TMP/home" skill
  local dot="$home/dotfile"
  rm -rf "$home"
  mkdir -p "$dot/nvim" "$dot/.claude/agents" "$home/brew/opt/fzf"
  print -r -- "# dotfile tmux config" > "$dot/.tmux.conf"
  print -r -- "# dotfile git config" > "$dot/.gitconfig"
  print -r -- "# dotfile zsh config" > "$dot/.zshrc"
  print -r -- "-- dotfile nvim config" > "$dot/nvim/init.lua"
  print -r -- "# global Claude instructions" > "$dot/CLAUDE_GLOBAL.md"
  print -r -- "# global Codex instructions" > "$dot/AGENTS_GLOBAL.md"
  cp "$ROOT/install-agent-skills.sh" "$dot/install-agent-skills.sh"
  for skill in $SHARED_SKILLS; do
    mkdir -p "$dot/.claude/skills/$skill"
    print -r -- "# $skill" > "$dot/.claude/skills/$skill/SKILL.md"
  done
  cp "$ROOT/Brewfile" "$dot/Brewfile"
  mkdir -p "$dot/assets" && cp -R "$ROOT/assets/runcat" "$dot/assets/"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$HOME/fzf.calls"\n' > "$home/brew/opt/fzf/install"
  chmod +x "$home/brew/opt/fzf/install"
}

# tree_snapshot — print each path in the sandbox HOME with its type and its link target or checksum.
# The snapshot ignores the *.calls logs and the brew.installed state of the fakes.
tree_snapshot() {
  local entry
  (cd "$TMP/home" && find . ! -name '*.calls' ! -name brew.installed | LC_ALL=C sort | while IFS= read -r entry; do
    if [[ -L "$entry" ]]; then
      print -r -- "link $entry -> $(readlink "$entry")"
    elif [[ -d "$entry" ]]; then
      print -r -- "folder $entry"
    else
      print -r -- "file $entry $(shasum < "$entry" | cut -c1-40)"
    fi
  done)
}

# duplicate_lines <file>... — print each line that occurs more than one time in a sandbox HOME file.
duplicate_lines() {
  local file
  for file in "$@"; do
    [[ -f "$TMP/home/$file" ]] || continue
    sort "$TMP/home/$file" | uniq -d | sed "s|^|$file: |"
  done
}

# self_links — print each link in the sandbox HOME that points to the folder that holds it.
self_links() {
  local link
  find "$TMP/home" -type l | while IFS= read -r link; do
    if [[ "$link" -ef "${link:h}" ]]; then print -r -- "${link#$TMP/home/}"; fi
  done
}

# backups <snapshot> — print the snapshot lines of backup paths.
backups() { print -r -- "$1" | grep -F '.bak' }

# run_step <shell code> — run install.sh functions in package mode. Sets ERR and RC.
run_step() { run_installer false "$1"; }

# run_full_install — run install.sh with no arguments and answer yes to each question. Sets RC.
run_full_install() {
  yes y | env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" BELUGA_APP="$TMP/home/Applications/Beluga.app" RUNCAT_APP="$TMP/home/Applications/RunCat.app" RUNCAT_NEO_APP="$TMP/home/Applications/RunCatNeo.app" \
    /bin/bash "$ROOT/install.sh" > "$TMP/out" 2> "$TMP/err"
  RC=${pipestatus[2]}
}

# assert_idempotent <label> <runner> [<argument>...] — run the runner two times in the current sandbox HOME.
# The runner must set RC. The second run must succeed. It must not add rc lines, backups, links, files or folders.
assert_idempotent() {
  local label="$1" first second
  shift
  "$@"
  assert_exit "$RC" 0 "$label: the first run succeeds"
  first="$(tree_snapshot)"
  "$@"
  assert_exit "$RC" 0 "$label: the second run succeeds"
  second="$(tree_snapshot)"
  assert_eq "$(duplicate_lines .zshrc_ext .zshrc_additional_plugins)" "" "$label: the rc files have no duplicate lines"
  assert_eq "$(self_links)" "" "$label: no link points to the folder that holds it"
  assert_eq "$(backups "$second")" "$(backups "$first")" "$label: the second run makes no backup"
  assert_eq "$(diff <(print -r -- "$first") <(print -r -- "$second"))" "" "$label: the second run does not change the file tree"
}

echo "install: the tmux step is idempotent"
print -r -- tmux > "$TMP/home/brew.installed"
run_installer false install_tmux
assert_exit "$RC" 0 "first tmux configuration succeeds"
assert_eq "$(calls git)" "clone https://github.com/tmux-plugins/tpm $TMP/home/.tmux/plugins/tpm" "first run clones tpm"
assert_eq "$(readlink "$TMP/home/.tmux.conf")" "$TMP/home/dotfile/.tmux.conf" "first run links .tmux.conf"
reset_calls
run_installer false install_tmux
assert_exit "$RC" 0 "second tmux configuration succeeds"
assert_eq "$(calls git)" "" "second run does not clone tpm again"
assert_eq "$(readlink "$TMP/home/.tmux.conf")" "$TMP/home/dotfile/.tmux.conf" "second run keeps the link"
rm "$TMP/home/.tmux.conf"
print -r -- "# user tmux config" > "$TMP/home/.tmux.conf"
run_installer false install_tmux
assert_exit "$RC" 0 "a different .tmux.conf does not stop the install"
assert_eq "$(<"$TMP/home/.tmux.conf")" "# user tmux config" "the installer keeps a different .tmux.conf"
assert_contains "$ERR" "Warning: $TMP/home/.tmux.conf" "the installer warns about a different .tmux.conf"

echo "install: rust uses an existing rustup"
reset_calls
: > "$TMP/home/brew.installed"
mkdir -p "$TMP/home/.cargo/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "cargo-rustup $*" >> "$HOME/rustup.calls"\n' > "$TMP/home/.cargo/bin/rustup"
chmod +x "$TMP/home/.cargo/bin/rustup"
run_installer false 'PATH="$HOME/.cargo/bin:$PATH"; install_rust'
assert_exit "$RC" 0 "rust succeeds with rustup on PATH"
assert_eq "$(calls brew | grep -c 'install rustup')" 0 "rustup on PATH skips brew install rustup"
assert_eq "$(calls rustup)" "cargo-rustup default stable" "rust uses the rustup on PATH"
reset_calls
rm -rf "$TMP/home/.cargo"
run_installer false install_rust
assert_exit "$RC" 0 "rust succeeds without rustup"
assert_eq "$(calls brew | grep -c '^install rustup|')" 1 "rust installs rustup with brew when it is missing"
assert_eq "$(calls rustup)" "brew-rustup default stable" "rust uses the brew rustup"

echo "install: only the full install upgrades every brew formula"
reset_calls
run_installer false install_prerequisites
assert_exit "$RC" 0 "package prerequisites succeed"
assert_eq "$(calls brew | grep -c '^upgrade|')" 0 "a package install does not run brew upgrade"
assert_eq "$(calls brew | grep '^install openssl' | cut -d'|' -f2)" 1 "package prerequisites do not upgrade installed formulae"
reset_calls
run_installer true install_prerequisites
assert_exit "$RC" 0 "full prerequisites succeed"
assert_eq "$(calls brew | grep -c '^upgrade|')" 1 "the full install runs brew upgrade"
reset_calls
env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" /bin/bash "$ROOT/install.sh" --dry-run tmux > "$TMP/out" 2>&1
assert_exit "$?" 0 "the package dry run succeeds"
assert_contains "$(<"$TMP/out")" "Skip the global brew upgrade" "the package dry run shows that it skips brew upgrade"
assert_eq "$(calls brew)" "" "the dry run does not call brew"

echo "install: the neovim step is idempotent"
reset_home
assert_idempotent neovim run_step 'install_package neovim'
assert_eq "$(readlink "$TMP/home/.config/nvim")" "$TMP/home/dotfile/nvim" "neovim links ~/.config/nvim to the dotfile nvim folder"
assert_eq "$(grep -cxF "source $TMP/home/dotfile/.zshrc_vim_ext" "$TMP/home/.zshrc_ext")" 1 "neovim adds the vim source line one time"
# The live machine: the link and the line exist. An earlier run moved a link to nvim.bak.
reset_home
mkdir -p "$TMP/home/.config"
ln -s "$TMP/home/dotfile/nvim" "$TMP/home/.config/nvim"
ln -s "$TMP/home/dotfile/nvim" "$TMP/home/.config/nvim.bak"
print -r -- "source $TMP/home/dotfile/.zshrc_vim_ext" > "$TMP/home/.zshrc_ext"
before="$(tree_snapshot)"
run_installer false 'install_package neovim'
assert_exit "$RC" 0 "neovim succeeds when its link exists"
assert_eq "$(self_links)" "" "neovim does not make a link in the dotfile nvim folder"
assert_eq "$(tree_snapshot)" "$before" "neovim changes nothing when its link and its line exist"
# A user nvim folder goes to a new backup. An older nvim.bak folder stays as it is.
reset_home
mkdir -p "$TMP/home/.config/nvim" "$TMP/home/.config/nvim.bak"
print -r -- "-- user nvim config" > "$TMP/home/.config/nvim/init.lua"
print -r -- "-- older backup" > "$TMP/home/.config/nvim.bak/init.lua"
run_installer false 'install_package neovim'
assert_exit "$RC" 0 "neovim succeeds when a user nvim folder exists"
assert_eq "$(readlink "$TMP/home/.config/nvim")" "$TMP/home/dotfile/nvim" "neovim replaces the user nvim folder with the link"
assert_eq "$(ls "$TMP/home/.config/nvim.bak")" "init.lua" "neovim does not move the user folder into nvim.bak"
assert_eq "$(<"$TMP/home/.config/nvim.bak/init.lua")" "-- older backup" "neovim keeps the older nvim.bak"
new_backups=("$TMP/home/.config"/nvim.bak.*/init.lua(N))
assert_eq "${#new_backups}" 1 "neovim makes one new backup"
assert_eq "$(cat $new_backups < /dev/null)" "-- user nvim config" "neovim moves the user folder to the new backup"

echo "install: each configure step is idempotent"
for package in tmux python node terraform gcloud docker claude-config gh fzf zsh 1password tailscale; do
  reset_home
  assert_idempotent "$package" run_step "install_package $package"
done
reset_home
assert_idempotent "core setup" run_step setup_core
assert_eq "$(readlink "$TMP/home/.gitconfig")" "$TMP/home/dotfile/.gitconfig" "core setup links ~/.gitconfig"
# A user file is in the way: the first run moves it to a backup. The second run makes no backup.
reset_home
print -r -- "# user zshrc" > "$TMP/home/.zshrc"
assert_idempotent "zsh with a user .zshrc" run_step 'install_package zsh'
assert_eq "$(readlink "$TMP/home/.zshrc")" "$TMP/home/dotfile/.zshrc" "zsh links ~/.zshrc"
assert_eq "$(cat "$TMP/home"/.zshrc.bak.*(N) < /dev/null)" "# user zshrc" "zsh moves the user .zshrc to a backup"
reset_home
mkdir -p "$TMP/home/.claude/agents"
print -r -- "# user agent" > "$TMP/home/.claude/agents/mine.md"
assert_idempotent "claude-config with a user agents folder" run_step 'install_package claude-config'
assert_eq "$(readlink "$TMP/home/.claude/agents")" "$TMP/home/dotfile/.claude/agents" "claude-config links ~/.claude/agents"
assert_eq "$(readlink "$TMP/home/.claude/skills")" "$TMP/home/dotfile/.claude/skills" "claude-config links ~/.claude/skills"
assert_eq "$(readlink "$TMP/home/.claude/CLAUDE.md")" "$TMP/home/dotfile/CLAUDE_GLOBAL.md" "claude-config links ~/.claude/CLAUDE.md"
assert_eq "$(readlink "$TMP/home/.codex/AGENTS.md")" "$TMP/home/dotfile/AGENTS_GLOBAL.md" "claude-config links ~/.codex/AGENTS.md"
assert_eq "$(cat "$TMP/home/.claude"/agents.bak.*/mine.md(N) < /dev/null)" "# user agent" "claude-config moves the user agents folder to a backup"
# The installer starts its line on a new line when the last line of ~/.zshrc_ext has no newline.
reset_home
printf 'export EDITOR=nvim' > "$TMP/home/.zshrc_ext"
run_installer false 'install_package terraform'
assert_eq "$(<"$TMP/home/.zshrc_ext")" "export EDITOR=nvim"$'\n'"source $TMP/home/dotfile/.zshrc_terraform_ext" "terraform adds its line after a last line with no newline"
# Only the exact line counts. A line in a comment does not stop the installer.
for package ext in claude-config claude docker docker; do
  reset_home
  print -r -- "# source $TMP/home/dotfile/.zshrc_${ext}_ext" > "$TMP/home/.zshrc_ext"
  run_installer false "install_package $package"
  assert_eq "$(grep -cxF "source $TMP/home/dotfile/.zshrc_${ext}_ext" "$TMP/home/.zshrc_ext")" 1 "$package adds its source line when only a comment names it"
done

echo "install: a backup never replaces an older backup"
reset_home
print -r -- "# older backup" > "$TMP/home/.gitconfig.bak"
print -r -- "# user git config 1" > "$TMP/home/.gitconfig"
run_installer false setup_core
assert_exit "$RC" 0 "core setup succeeds with a user .gitconfig"
rm "$TMP/home/.gitconfig"
print -r -- "# user git config 2" > "$TMP/home/.gitconfig"
run_installer false setup_core
assert_exit "$RC" 0 "core setup succeeds with a second user .gitconfig"
assert_eq "$(<"$TMP/home/.gitconfig.bak")" "# older backup" "core setup keeps the older .gitconfig.bak"
assert_eq "$(cat "$TMP/home"/.gitconfig.bak.*(N) < /dev/null)" "# user git config 1"$'\n'"# user git config 2" "core setup puts each user .gitconfig in its own backup"
assert_eq "$(readlink "$TMP/home/.gitconfig")" "$TMP/home/dotfile/.gitconfig" "core setup links ~/.gitconfig after the backup"

echo "install: a Brewfile entry installs with brew"
reset_home
reset_calls
: > "$TMP/home/brew.installed"
run_step 'install_package claude'
assert_exit "$RC" 0 "the claude app install succeeds"
assert_eq "$(calls brew | grep -c '^install --cask claude|')" 1 "a cask entry installs with brew install --cask"
reset_calls
run_step 'install_package bun'
assert_eq "$(calls brew | grep -c '^install oven-sh/bun/bun|')" 1 "a tap formula entry installs with its full brew name"
reset_calls
print -r -- bun > "$TMP/home/brew.installed"
run_step 'install_package bun'
assert_eq "$(calls brew | grep -c '^install')" 0 "an installed tap formula is not installed again"
env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" /bin/bash "$ROOT/install.sh" --list > "$TMP/out" 2>&1
assert_contains "$(<"$TMP/out")" $'\nbun\n' "--list shows the Brewfile entries"
assert_contains "$(<"$TMP/out")" $'\nbeluga' "--list shows the configured packages"
env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" /bin/bash "$ROOT/install.sh" --dry-run whatsapp > "$TMP/out" 2>&1
assert_contains "$(<"$TMP/out")" "brew install --cask whatsapp" "the dry run shows the brew command of a Brewfile entry"
env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" /bin/bash "$ROOT/install.sh" --dry-run arc > "$TMP/out" 2>&1
assert_exit "$?" 1 "a removed package (arc) is unknown"

echo "install: beluga installs the latest aarch64 dmg"
reset_home
reset_calls
# The fake curl prints a release with two dmg assets. With -o <file> it writes an empty file.
cat > "$TMP/fake/curl" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/curl.calls"
case "$*" in
  *" -o "*) : > "$3" ;;
  *releases/latest*) printf '{"assets":[{"browser_download_url":"https://example.test/Beluga_9.9.9_x64.dmg"},{"browser_download_url":"https://example.test/Beluga_9.9.9_aarch64.dmg"}]}\n' ;;
esac
exit 0
FAKE
# The fake hdiutil makes a Beluga.app folder at the mount point.
cat > "$TMP/fake/hdiutil" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/hdiutil.calls"
if [ "$1" = attach ]; then
  prev=""
  for arg; do
    if [ "$prev" = -mountpoint ]; then
      mkdir -p "$arg/Beluga.app/Contents" && echo app > "$arg/Beluga.app/Contents/Info.plist"
    fi
    prev="$arg"
  done
fi
exit 0
FAKE
chmod +x "$TMP/fake/curl" "$TMP/fake/hdiutil"
beluga_app="$TMP/home/Applications/Beluga.app"
mkdir -p "$TMP/home/Applications"
run_step "BELUGA_APP='$beluga_app'; install_package beluga"
assert_exit "$RC" 0 "the beluga install succeeds"
assert_contains "$(calls curl)" "https://example.test/Beluga_9.9.9_aarch64.dmg" "beluga downloads the aarch64 dmg"
assert_eq "$(cat "$beluga_app/Contents/Info.plist" 2>/dev/null)" "app" "beluga copies Beluga.app"
assert_eq "$(calls xattr)" "-dr com.apple.quarantine $beluga_app" "beluga removes the quarantine attribute"
assert_eq "$(calls hdiutil | grep -c '^detach')" 1 "beluga detaches the dmg"
reset_calls
run_step "BELUGA_APP='$beluga_app'; install_package beluga"
assert_eq "$(calls curl)" "" "beluga downloads nothing when the app exists"
assert_contains "$(<"$TMP/out")" "Beluga is already installed" "beluga reports the installed app"
# Put the logging fakes back for the next steps.
for name in curl hdiutil; do
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$HOME/%s.calls"\n' "$name" > "$TMP/fake/$name"
done

echo "install: the MCP step adds each server to Claude Code and Codex"
MCP_NAMES=$'agentweb\nbrowseros-neo\ncontext7\ndatadog\ngranola\nnotion\nopenaiDeveloperDocs\nparallel-search\nposthog\nratel\nratel-admin\nslack\nvibeflow'
# Slack needs a registered client. The public client ID belongs to Claude Code, so Codex does not get slack.
CODEX_MCP_NAMES="$(print -r -- "$MCP_NAMES" | grep -vx slack)"
codex_servers() { sed -n 's/^\[mcp_servers\.\(.*\)\]$/\1/p' "$TMP/home/.codex/config.toml" | LC_ALL=C sort; }
claude_servers() { LC_ALL=C sort "$TMP/home/claude.mcp" 2>/dev/null; }
reset_home
reset_calls
run_step configure_mcp_servers
assert_exit "$RC" 0 "the MCP step succeeds"
assert_eq "$(claude_servers)" "$MCP_NAMES" "Claude Code gets each MCP server"
assert_eq "$(codex_servers)" "$CODEX_MCP_NAMES" "Codex gets each MCP server but slack"
assert_contains "$(calls claude)" "mcp add --scope user --transport http context7 https://mcp.context7.com/mcp --header Authorization: Bearer SECRET-Context7-API-Key" "Claude Code gets the hosted context7 (no npx)"
assert_contains "$(calls claude)" "mcp add --scope user --transport http agentweb https://mcp.agentweb.us/mcp --header Authorization: Bearer SECRET-AgentWeb-API-Key" "Claude Code gets the agentweb key as a header"
assert_contains "$(calls claude)" "mcp add --scope user --transport http notion https://mcp.notion.com/mcp"$'\n' "an OAuth server has no header"
assert_contains "$(calls claude)" "mcp add --scope user --transport http --client-id 1601185624273.8899143856786 --callback-port 3118 slack https://mcp.slack.com/mcp"$'\n' "Claude Code gets slack with the registered client"
assert_contains "$(calls claude)" "mcp add --scope user --transport http ratel-admin https://app.ratel.sh/api/admin/mcp"$'\n' "Claude Code gets ratel-admin"
codex_config="$(<"$TMP/home/.codex/config.toml")"
assert_contains "$codex_config" $'[mcp_servers.context7]\nurl = "https://mcp.context7.com/mcp"\nhttp_headers = { Authorization = "Bearer SECRET-Context7-API-Key" }' "Codex gets the hosted context7 (no npx)"
assert_contains "$codex_config" $'[mcp_servers.parallel-search]\nurl = "https://search.parallel.ai/mcp"\nhttp_headers = { Authorization = "Bearer SECRET-Parallel-API-Key" }' "Codex gets the parallel-search header"
assert_contains "$codex_config" $'[mcp_servers.datadog]\nurl = "https://mcp.datadoghq.eu/v1/mcp?toolsets=all"\n' "Codex gets the datadog url"
assert_eq "$(sort -u "$TMP/home/op.env")" "OP_BIOMETRIC_UNLOCK_ENABLED=true" "the MCP step reads the keys with the 1Password app integration on"
assert_eq "$(cat "$TMP/out" "$TMP/err" | grep -c SECRET)" 0 "no key shows in the output"
assert_contains "$(<"$TMP/out")" "Sign in to the OAuth MCP servers on this Mac: notion granola posthog ratel ratel-admin datadog slack vibeflow" "the step lists the OAuth servers"
before="$(tree_snapshot)"
reset_calls
run_step configure_mcp_servers
assert_exit "$RC" 0 "the second MCP step succeeds"
assert_eq "$(calls claude | grep -c 'mcp add')" 0 "the second run adds nothing to Claude Code"
assert_eq "$(tree_snapshot)" "$before" "the second run does not change the Codex config"
assert_eq "$(calls op)" "" "the second run reads no key"

echo "install: a missing key skips only its MCP server"
reset_home
reset_calls
print -r -- Context7-API-Key > "$TMP/home/op.missing"
run_step configure_mcp_servers
assert_exit "$RC" 0 "the MCP step succeeds with a missing key"
assert_eq "$(claude_servers)" "$(print -r -- "$MCP_NAMES" | grep -vx context7)" "Claude Code gets every server but context7"
assert_eq "$(codex_servers)" "$(print -r -- "$CODEX_MCP_NAMES" | grep -vx context7)" "Codex gets every server but context7"
assert_contains "$ERR" "Warning: MCP context7: no key" "the step warns about the missing key"
assert_eq "$(cat "$TMP/out" "$TMP/err" | grep -c SECRET)" 0 "no key shows in the output"

echo "install: Codex gets Slack from its plugin"
reset_home
reset_calls
run_step install_codex_slack_plugin
assert_exit "$RC" 0 "the Codex Slack step succeeds"
assert_contains "$(calls codex)" "plugin add slack@openai-curated-remote" "Codex gets the Slack plugin"
mkdir -p "$TMP/home/.codex/plugins/cache/openai-curated-remote/slack"
reset_calls
run_step install_codex_slack_plugin
assert_eq "$(calls codex)" "" "the second run does not install the Slack plugin again"
reset_home
run_step 'codex() { return 1; }; install_codex_slack_plugin'
assert_exit "$RC" 0 "a failed Slack plugin does not stop the install"
assert_contains "$ERR" "Warning: Codex: the Slack plugin is not installed" "the step warns about the failed Slack plugin"

echo "install: a stdio MCP server gets its key as the last argument"
reset_home
reset_calls
run_step 'MCP_SERVERS=("local|stdio|npx -y local-mcp --api-key|key|op://Remote Agents/Local/credential|"); configure_mcp_servers'
assert_contains "$(calls claude)" "mcp add --scope user local -- npx -y local-mcp --api-key SECRET-Local" "Claude Code gets the command and the key"
assert_contains "$(<"$TMP/home/.codex/config.toml")" $'[mcp_servers.local]\ncommand = "npx"\nargs = ["-y", "local-mcp", "--api-key", "SECRET-Local"]' "Codex gets the command and the key"

echo "install: the key env var wins over 1Password"
reset_home
reset_calls
run_step 'AW_API_KEY=ENV-SECRET-aw; configure_mcp_servers'
assert_contains "$(<"$TMP/home/.codex/config.toml")" 'Authorization = "Bearer ENV-SECRET-aw"' "agentweb uses AW_API_KEY"
assert_eq "$(calls op | grep -c AgentWeb)" 0 "agentweb does not read 1Password when AW_API_KEY is set"
assert_eq "$(cat "$TMP/out" "$TMP/err" | grep -c SECRET)" 0 "no key shows in the output"

echo "install: package mode never prompts"
reset_home
reset_calls
run_step 'read() { case " $* " in *" -p "*) printf "%s\n" "$*" >> "$HOME/prompts" ;; esac; builtin read "$@"; }
BELUGA_APP="$HOME/Applications/Beluga.app"; main "${CONFIGURED_PACKAGES[@]}"'
assert_eq "$(cat "$TMP/home/prompts" 2>/dev/null)" "" "no read prompt runs in package mode"
assert_eq "$(calls chsh)" "" "package mode does not run chsh (it asks for a password)"
assert_contains "$(calls fzf)" "--key-bindings --completion --no-update-rc" "package mode runs the fzf install with no questions"
assert_eq "$(calls gcloud | grep -c 'auth login')" 0 "package mode does not start the gcloud sign-in"
assert_contains "$(<"$TMP/out")" "skipped gcloud: sign in: gcloud auth login" "package mode reports the gcloud sign-in as skipped"

echo "install: one failed package does not stop the others"
reset_home
reset_calls
print -r -- gh > "$TMP/home/brew.fail"
env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" /bin/bash "$ROOT/install.sh" gh tmux > "$TMP/out" 2> "$TMP/err" < /dev/null
assert_exit "$?" 1 "the install exits non-zero when a package fails"
assert_contains "$(<"$TMP/out")" $'\nfailed gh: ' "the summary reports the failed package"
assert_contains "$(<"$TMP/out")" $'\nok tmux' "the summary reports the next package as ok"
assert_eq "$(calls brew | grep -c '^install tmux|')" 1 "the install continues after the failed package"
reset_home
reset_calls
env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" RUNCAT_APP="$TMP/home/Applications/RunCat.app" RUNCAT_NEO_APP="$TMP/home/Applications/RunCatNeo.app" /bin/bash "$ROOT/install.sh" tmux > "$TMP/out" 2> "$TMP/err" < /dev/null
assert_exit "$?" 0 "the install exits 0 when each package is ok"
assert_contains "$(<"$TMP/out")" $'\nok tmux' "the summary has one line for the package"

echo "install: runcat adds the ratel runner to RunCat"
RUNNER_ID=1769D649-A2D2-436C-8736-839D22A28CF7.com.self
runcat_dir="$TMP/home/Library/Containers/com.kyome.RunCat/Data/Library/Application Support/RunCat"
runcat_list() { jq -c . "$runcat_dir/custom_runners.json" 2>/dev/null; }
# No app: skip, do not fail.
reset_home
reset_calls
run_step 'main runcat'
assert_exit "$RC" 0 "runcat succeeds when RunCat is not installed"
assert_contains "$(<"$TMP/out")" "skipped runcat: install RunCat from the App Store" "runcat prints the App Store skip line"
assert_eq "$(calls defaults)$(calls osascript)" "" "runcat changes nothing without the app"
# The app is installed: copy the frames, add the runner, select it, open RunCat.
reset_home
reset_calls
mkdir -p "$TMP/home/Applications/RunCat.app"
assert_idempotent runcat run_step 'install_package runcat'
assert_eq "$(ls "$runcat_dir/$RUNNER_ID")" $'page-0.png\npage-1.png\npage-2.png\npage-3.png\npage-4.png\npage-5.png' "runcat copies the 6 frames"
assert_eq "$(cmp -s "$ROOT/assets/runcat/ratel/page-3.png" "$runcat_dir/$RUNNER_ID/page-3.png" && echo same)" same "runcat copies the frames as they are"
assert_eq "$(runcat_list)" '[{"id":"'"$RUNNER_ID"'","order":[0,1,2,3,4,5],"name":"ratel","template":true}]' "runcat makes custom_runners.json with the ratel entry"
assert_eq "$(<"$TMP/home/defaults.com.kyome.RunCat.runnerId")" "$RUNNER_ID" "runcat selects the ratel runner (runnerId)"
assert_eq "$(calls osascript | grep -c 'quit app \"RunCat\"')" 1 "runcat quits RunCat one time, before the change"
assert_eq "$(calls open)" "-a RunCat" "runcat opens RunCat one time, after the change"
# Other runners stay. A second run adds no duplicate.
reset_home
mkdir -p "$TMP/home/Applications/RunCat.app" "$runcat_dir"
print -r -- '[{"id":"OTHER.com.self","order":[0],"name":"cat","template":false}]' > "$runcat_dir/custom_runners.json"
run_step 'install_package runcat'
run_step 'install_package runcat'
assert_eq "$(runcat_list)" '[{"id":"OTHER.com.self","order":[0],"name":"cat","template":false},{"id":"'"$RUNNER_ID"'","order":[0,1,2,3,4,5],"name":"ratel","template":true}]' "runcat keeps the other runners and adds ratel one time"
# macOS blocks the write into the container: print the hand-made hint and continue.
reset_home
reset_calls
mkdir -p "$TMP/home/Applications/RunCat.app" "$runcat_dir"
chmod 555 "$runcat_dir"
run_step 'main runcat'
chmod 755 "$runcat_dir"
assert_exit "$RC" 0 "runcat does not fail when the write is blocked"
assert_contains "$(<"$TMP/out")" "skipped runcat: macOS blocked the write. Add it by hand: RunCat > Self-made Runners, select the 6 frames in ~/dotfile/assets/runcat/ratel/" "runcat prints the hand-made hint"
assert_eq "$(calls defaults | grep -c write)" 0 "runcat does not select a runner that it did not add"
reset_home

echo "install: runcat adds the ratel runner to RunCat Neo"
NEO_ID=1769D649-A2D2-436C-8736-839D22A28CF7
neo_dir="$TMP/home/Library/Containers/com.kyome.Neo.RunCat/Data/Library/Application Support/RunCatNeo"
neo_list() { jq -c . "$neo_dir/CUSTOM_RUNNERS.json" 2>/dev/null; }
neo_selected() { cat "$TMP/home/defaults.com.kyome.Neo.RunCat.RUNNER_ID" 2>/dev/null; }
# RunCat Neo is installed: copy the frames as frame-N.png, add the runner, select it, open RunCat Neo.
reset_home
reset_calls
mkdir -p "$TMP/home/Applications/RunCatNeo.app"
assert_idempotent "runcat neo" run_step 'install_package runcat'
assert_eq "$(ls "$neo_dir/$NEO_ID")" $'frame-0.png\nframe-1.png\nframe-2.png\nframe-3.png\nframe-4.png\nframe-5.png' "runcat neo copies the 6 frames as frame-N.png"
assert_eq "$(cmp -s "$ROOT/assets/runcat/ratel/page-3.png" "$neo_dir/$NEO_ID/frame-3.png" && echo same)" same "runcat neo copies page-3.png to frame-3.png"
assert_eq "$(neo_list)" '[{"frameOrder":[0,1,2,3,4,5],"id":"'"$NEO_ID"'","isTemplate":true,"name":"ratel"}]' "runcat neo makes CUSTOM_RUNNERS.json with the ratel entry"
assert_eq "$(neo_selected)" "$NEO_ID" "runcat neo selects the ratel runner (RUNNER_ID)"
assert_eq "$(calls osascript | grep -c 'quit app \"RunCatNeo\"')" 1 "runcat neo quits RunCat Neo one time, before the change"
assert_eq "$(calls open)" "-a RunCatNeo" "runcat neo opens RunCat Neo one time, after the change"
assert_eq "$(ls "$TMP/home/Library/Containers" 2>/dev/null)" "com.kyome.Neo.RunCat" "runcat neo does not touch the classic RunCat container"
# A ratel runner made by hand keeps its id and its frames. Other runners stay.
reset_home
reset_calls
mkdir -p "$TMP/home/Applications/RunCatNeo.app" "$neo_dir/HAND-ID"
for i in 0 1 2 3 4 5; do print -r -- "hand $i" > "$neo_dir/HAND-ID/frame-$i.png"; done
print -r -- '[{"frameOrder":[0],"id":"OTHER","isTemplate":false,"name":"cat"},{"frameOrder":[0,1,2,3,4,5],"id":"HAND-ID","isTemplate":true,"name":"ratel"}]' > "$neo_dir/CUSTOM_RUNNERS.json"
print -r -- HAND-ID > "$TMP/home/defaults.com.kyome.Neo.RunCat.RUNNER_ID"
run_step 'main runcat'
assert_contains "$(<"$TMP/out")" $'\nok runcat' "runcat neo accepts a ratel runner made by hand"
assert_eq "$(<"$neo_dir/HAND-ID/frame-0.png")" "hand 0" "runcat neo keeps the frames of a runner made by hand"
assert_eq "$(calls osascript)$(calls open)" "" "runcat neo does not restart RunCat Neo when the runner is ready"
# The runner exists by hand but RunCat Neo selects another runner: select ratel with its existing id.
reset_calls
print -r -- cat > "$TMP/home/defaults.com.kyome.Neo.RunCat.RUNNER_ID"
run_step 'main runcat'
assert_eq "$(neo_selected)" HAND-ID "runcat neo selects the existing ratel id"
assert_eq "$(neo_list)" '[{"frameOrder":[0],"id":"OTHER","isTemplate":false,"name":"cat"},{"frameOrder":[0,1,2,3,4,5],"id":"HAND-ID","isTemplate":true,"name":"ratel"}]' "runcat neo adds no second ratel entry"
# macOS blocks the write into the RunCat Neo container: print the hand-made hint and continue.
reset_home
reset_calls
mkdir -p "$TMP/home/Applications/RunCatNeo.app" "$neo_dir"
chmod 555 "$neo_dir"
run_step 'main runcat'
chmod 755 "$neo_dir"
assert_exit "$RC" 0 "runcat neo does not fail when the write is blocked"
assert_contains "$(<"$TMP/out")" "skipped runcat: macOS blocked the write. Add it by hand: RunCat Neo > Settings > Custom Runners, select the 6 frames in ~/dotfile/assets/runcat/ratel/" "runcat neo prints the hand-made hint"
assert_eq "$(calls defaults | grep -c write)" 0 "runcat neo does not select a runner that it did not add"
reset_home

echo "install: --check reports the missing items and changes nothing"
# check_install — run install.sh --check in the sandbox HOME. Sets RC.
check_install() {
  env -i HOME="$TMP/home" PATH="$TMP/fake:$SYSTEM_PATH" BELUGA_APP="$TMP/home/Applications/Beluga.app" RUNCAT_APP="$TMP/home/Applications/RunCat.app" RUNCAT_NEO_APP="$TMP/home/Applications/RunCatNeo.app" \
    /bin/bash "$ROOT/install.sh" --check > "$TMP/out" 2> "$TMP/err" < /dev/null
  RC=$?
}
reset_home
reset_calls
before="$(tree_snapshot)"
check_install
out="$(<"$TMP/out")"
assert_exit "$RC" 1 "--check exits 1 when an item is missing"
for line in "missing brewfile ripgrep" "missing package runcat" "missing package tmux" "missing link ~/.zshrc" "missing mcp-claude notion" "missing mcp-codex context7" "missing mcp-codex slack" "missing 1password signed-in"; do
  assert_contains "$out"$'\n' $'\n'"$line"$'\n' "--check prints: $line"
done
assert_eq "$(tree_snapshot)" "$before" "--check does not change the sandbox HOME"
assert_eq "$(calls brew | grep -c '^install')" 0 "--check installs nothing"
assert_eq "$(calls claude | grep -c 'mcp add')" 0 "--check adds no MCP server"
assert_eq "$(cat "$TMP/out" "$TMP/err" | grep -c SECRET)" 0 "--check prints no key"
# A complete Mac: each item is present.
reset_home
home="$TMP/home"
brewfile_names=(${(f)"$(sed -nE 's/^(brew|cask) "([^"]+)".*/\2/p' "$ROOT/Brewfile")"})
{ print -l ${brewfile_names:t}
  print -l zsh zsh-syntax-highlighting starship zoxide pyenv pipx nvm gh rustup terraform gcloud-cli orbstack tmux neovim 1password 1password-cli tailscale-app; } > "$home/brew.installed"
mkdir -p "$home/.nvm/versions/node/v99" "$home/.tmux/plugins/tpm" "$home/.config" "$home/.claude" "$home/.codex" "$home/.local/bin" "$home/Applications/Beluga.app"
: > "$home/.fzf.zsh"
ln -s "$home/dotfile/.zshrc" "$home/.zshrc"
ln -s "$home/dotfile/.gitconfig" "$home/.gitconfig"
ln -s "$home/dotfile/nvim" "$home/.config/nvim"
ln -s "$home/dotfile/CLAUDE_GLOBAL.md" "$home/.claude/CLAUDE.md"
ln -s "$home/dotfile/.claude/skills" "$home/.claude/skills"
ln -s "$home/dotfile/AGENTS_GLOBAL.md" "$home/.codex/AGENTS.md"
print -r -- "$MCP_NAMES" > "$home/claude.mcp"
for name in ${(f)MCP_NAMES}; do printf '[mcp_servers.%s]\n' "$name"; done > "$home/.codex/config.toml"
mkdir -p "$home/.codex/plugins/cache/openai-curated-remote/slack"
: > "$home/op.signedin"
runcat_support="$home/Library/Containers/com.kyome.RunCat/Data/Library/Application Support/RunCat"
mkdir -p "$home/Applications/RunCat.app" "$runcat_support/$RUNNER_ID"
cp "$ROOT"/assets/runcat/ratel/page-*.png "$runcat_support/$RUNNER_ID/"
print -r -- "[$(<"$ROOT/assets/runcat/ratel/runner.json")]" > "$runcat_support/custom_runners.json"
print -r -- "$RUNNER_ID" > "$home/defaults.com.kyome.RunCat.runnerId"
printf '#!/bin/sh\n' > "$home/.local/bin/grok" && chmod +x "$home/.local/bin/grok"
check_install
assert_exit "$RC" 0 "--check exits 0 when each item is present"
assert_eq "$(grep -c '^missing' "$TMP/out")" 0 "--check prints no missing item"
assert_contains "$(<"$TMP/out")" $'\nok package claude-config\n' "--check prints one ok line per configured package"
assert_contains "$(<"$TMP/out")" $'\nok mcp-codex vibeflow\n' "--check prints one ok line per Codex MCP server"

echo "install: the full interactive install is idempotent"
reset_home
print -r -- "# user zshrc" > "$TMP/home/.zshrc"
assert_idempotent "full install" run_full_install
assert_contains "$(<"$TMP/out")" "Done!" "the second full install completes"
test_summary
