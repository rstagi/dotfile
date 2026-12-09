#!/bin/zsh
# Check bootstrap.sh with a private HOME and fake external commands. The test installs nothing.
# The fakes keep their state in $HOME/state and log each call to $HOME/<name>.calls.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$HERE/lib.sh"
TMP="$(mktemp -d /tmp/bootstrap.XXXXXX)"
TMP="${TMP:A}"
trap 'rm -rf "$TMP"' EXIT
SYSTEM_PATH=/usr/bin:/bin:/usr/sbin:/sbin
FAKE="$TMP/fake"
# LIB holds the fakes that an install step puts in place (brew, claude, op, beluga). They are not on PATH at the start.
LIB="$TMP/lib"
mkdir -p "$FAKE" "$LIB"

# fake <name> <body> — write an executable fake that logs its arguments, then runs <body>.
fake() {
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$HOME/%s.calls"\nmkdir -p "$HOME/state"\n%s\n' "$2" "$3" > "$1/$2"
  chmod +x "$1/$2"
}
fake "$FAKE" xcode-select '
case "$1" in
  -p) [ -f "$HOME/state/xcode" ] ;;
  --install) touch "$HOME/state/xcode" ;;
esac'
fake "$FAKE" sudo 'exit 0'
fake "$FAKE" hdiutil 'exit 0'
fake "$FAKE" curl "
case \"\$*\" in
  *Homebrew/install*) printf 'mkdir -p \"\$BREW_BIN_DIR\" && cp \"%s/brew\" \"\$BREW_BIN_DIR/brew\"\\n' '$LIB' ;;
  *claude.ai/install.sh*) printf 'mkdir -p \"\$HOME/.local/bin\" && cp \"%s/claude\" \"\$HOME/.local/bin/claude\"\\n' '$LIB' ;;
esac"
fake "$FAKE" git '
if [ "$1" = clone ]; then
  mkdir -p "$3/.git"
  printf "#!/bin/sh\\nprintf \"%%s\\\\n\" \"\$*\" >> \"\$HOME/install.calls\"\\ncase \"\$1\" in\\n  1password) mkdir -p \"\$ONEPASSWORD_APP\" && cp \"%s/op\" \"\$(dirname \"\$BREW_BIN\")/op\" ;;\\n  beluga) mkdir -p \"\$BELUGA_APP\" ;;\\nesac\\n" "'"$LIB"'" > "$3/install.sh"
  chmod +x "$3/install.sh"
fi'
fake "$FAKE" open "
case \"\$*\" in
  *Beluga*) mkdir -p \"\$BELUGA_APP/Contents/MacOS\" && cp '$LIB/node' \"\$BELUGA_APP/Contents/MacOS/node\" && touch \"\$HOME/state/beluga.running\" ;;
esac"
# The node of Beluga.app runs the beluga CLI: "node <cli.js> <argument...>". The first run of the app makes it.
# The app does not write ~/.local/bin/beluga here: on a new Mac that wrapper can be missing.
fake "$LIB" node "shift
exec '$LIB/beluga' \"\$@\""
fake "$LIB" brew '[ "$1" = shellenv ] && printf "export PATH=\"%s:\$PATH\"\n" "$(dirname "$0")"'
fake "$LIB" claude '
case "$1 $2" in
  "auth status") if [ -f "$HOME/state/claude.auth" ]; then echo "{\"loggedIn\": true}"; else echo "{\"loggedIn\": false}"; exit 1; fi ;;
  "auth login")
    # Log the device of stdin. /dev/tty here means the kqueue bug: Bun fails with EINVAL on it.
    tty > "$HOME/state/claude.stdin" 2>/dev/null
    [ -f "$HOME/state/claude.loginfail" ] && exit 1
    touch "$HOME/state/claude.auth" ;;
esac'
# The fake op: "op account list" prints $HOME/state/op.accounts. Call <n> of "op vault list" follows line <n> of
# $HOME/state/op.script (the last line after the end, "ok" when there is no script):
#   ok      print a fake secret (it must not show) and succeed
#   ctrlc   send SIGINT to the bootstrap, as Ctrl+C in the terminal does, and fail
#   <text>  print "[ERROR] <text>" to stderr and fail
fake "$LIB" op '
printf "OP_BIOMETRIC_UNLOCK_ENABLED=%s\n" "${OP_BIOMETRIC_UNLOCK_ENABLED:-unset}" >> "$HOME/state/op.env"
if [ "$1 $2" = "account list" ]; then cat "$HOME/state/op.accounts" 2>/dev/null; exit 0; fi
count=$(( $(cat "$HOME/state/op.count" 2>/dev/null || echo 0) + 1 ))
echo "$count" > "$HOME/state/op.count"
step="$(sed -n "${count}p" "$HOME/state/op.script" 2>/dev/null)"
[ -n "$step" ] || step="$(tail -n 1 "$HOME/state/op.script" 2>/dev/null)"
case "${step:-ok}" in
  ok) echo "SECRET-vault" ;;
  ctrlc) kill -INT "$PPID"; echo "[ERROR] interrupted" >&2; exit 1 ;;
  *) echo "[ERROR] 2026/12/09 10:00:00 $step" >&2; exit 1 ;;
esac'
fake "$LIB" beluga '
case "$1 $2" in
  "status --json") if [ -f "$HOME/state/beluga.running" ]; then echo "{\"running\": true}"; else echo "{\"running\": false}"; exit 1; fi ;;
  "project list") cat "$HOME/state/beluga.projects" 2>/dev/null ;;
  "project add") printf "%-20s %s  (0 worktrees)\n" "$(basename "$3")" "$(printf "%s" "$3" | sed "s|^$HOME|~|")" >> "$HOME/state/beluga.projects" ;;
  "mcp status") if [ -f "$HOME/state/beluga.mcp" ]; then echo "External agents: on, at http://127.0.0.1:7778/mcp"; else echo "External agents: off"; fi ;;
  "mcp on") [ -f "$HOME/state/beluga.mcpbroken" ] || touch "$HOME/state/beluga.mcp"; echo "External agents: on, at http://127.0.0.1:7778/mcp" ;;
  "chat start")
    if [ ! -f "$HOME/state/beluga.mcp" ] || [ -f "$HOME/state/beluga.chatnolisten" ]; then
      echo "Beluga is not listening for agents. Run: beluga mcp on" >&2; exit 1
    fi
    printf "%s\n" "$4" > "$HOME/state/chat.message"; echo "chat-123" ;;
esac'

# reset_home — make a new empty sandbox HOME: a fresh Mac.
reset_home() {
  rm -rf "$TMP/home"
  mkdir -p "$TMP/home"
}
calls() { cat "$TMP/home/$1.calls" 2>/dev/null; }
reset_calls() { rm -f "$TMP/home"/*.calls(N); }

# The keys that the user types: the input of the interactive tools. Each line is one Enter. /dev/null: no input.
KEYS=/dev/null
# run_bootstrap [<argument>...] — run bootstrap.sh in the sandbox HOME. Sets RC and OUT.
run_bootstrap() {
  local home="$TMP/home"
  env -i HOME="$home" PATH="$FAKE:$SYSTEM_PATH" BREW_BIN="$home/homebrew/bin/brew" BREW_BIN_DIR="$home/homebrew/bin" \
    BELUGA_APP="$home/Applications/Beluga.app" ONEPASSWORD_APP="$home/Applications/1Password.app" \
    BOOTSTRAP_POLL_SECONDS=0 BOOTSTRAP_MAX_POLLS=20 BOOTSTRAP_TTY="$KEYS" \
    /bin/bash "$ROOT/bootstrap.sh" "$@" > "$TMP/out" 2>&1 < /dev/null
  RC=$?
  OUT="$(<"$TMP/out")"
}

# run_in_terminal <tty|pipe> — run bootstrap.sh in a new pseudo-terminal, with no BOOTSTRAP_TTY. Sets RC and OUT.
# tty: stdin is the terminal (bash -c "$(curl ...)"). pipe: the script comes on stdin (curl | bash).
run_in_terminal() {
  local home="$TMP/home" command="/bin/bash '$ROOT/bootstrap.sh'"
  [[ "$1" == pipe ]] && command="cat '$ROOT/bootstrap.sh' | /bin/bash"
  script -q /dev/null env -i HOME="$home" PATH="$FAKE:$SYSTEM_PATH" BREW_BIN="$home/homebrew/bin/brew" \
    BELUGA_APP="$home/Applications/Beluga.app" ONEPASSWORD_APP="$home/Applications/1Password.app" \
    BOOTSTRAP_POLL_SECONDS=0 BOOTSTRAP_MAX_POLLS=20 /bin/bash -c "$command" > "$TMP/out" 2>&1 < /dev/null
  RC=$?
  OUT="$(<"$TMP/out")"
}

# tree_snapshot — print each path in the sandbox HOME with its type. Ignore the *.calls logs.
tree_snapshot() {
  (cd "$TMP/home" && find . ! -name '*.calls' | LC_ALL=C sort)
}

echo "bootstrap: a fresh Mac runs each step in order"
reset_home
mkdir -p "$TMP/home/state" && printf 'authorization timeout\nok\n' > "$TMP/home/state/op.script"
printf '\n\n' > "$TMP/keys"
KEYS="$TMP/keys"
run_bootstrap
KEYS=/dev/null
assert_exit "$RC" 0 "the bootstrap succeeds"
assert_contains "$(calls xcode-select)" "--install" "step 1 installs the command-line tools"
assert_eq "$(calls sudo)" "-v" "step 2 asks for the password one time, before the Homebrew install"
assert_contains "$(calls curl)" "Homebrew/install" "step 2 runs the Homebrew install script"
assert_eq "$(grep -c 'brew shellenv' "$TMP/home/.zprofile")" 1 "step 2 adds brew shellenv to ~/.zprofile"
assert_eq "$(calls git)" "clone https://github.com/rstagi/dotfile.git $TMP/home/dotfile" "step 3 clones the dotfile repo over HTTPS"
assert_eq "$(calls install)" $'1password\nbeluga' "steps 4 and 6 use install.sh for 1Password and Beluga"
assert_eq "$(cat "$TMP/home/state/op.count")" 2 "step 4 tries op vault list again after Enter"
assert_contains "$OUT" "[ERROR] 2026/12/09 10:00:00 authorization timeout" "step 4 shows the op error"
assert_contains "$OUT" "Hint: click Authorize" "step 4 shows the hint for an authorization timeout"
assert_contains "$OUT" "Press Enter to try again, or Ctrl+C to skip this step." "step 4 asks for Enter after a failure"
assert_contains "$OUT" "1Password: signed in." "step 4 reports the sign-in"
assert_eq "$(sort -u "$TMP/home/state/op.env")" "OP_BIOMETRIC_UNLOCK_ENABLED=true" "step 4 runs op with the app integration on (OP_BIOMETRIC_UNLOCK_ENABLED=true)"
assert_contains "$(calls op)" "vault list --account my.1password.com" "step 4 checks the my.1password.com account"
assert_contains "$OUT" "Integrate with 1Password CLI" "step 4 tells the user to turn on the CLI integration"
assert_contains "$(calls open)" "1Password.app" "step 4 opens 1Password"
assert_contains "$(calls curl)" "https://claude.ai/install.sh" "step 5 installs the Claude Code CLI"
assert_contains "$(calls claude)" "auth login" "step 5 starts the Claude sign-in"
assert_contains "$(calls open)" "Beluga.app" "step 6 opens Beluga"
assert_contains "$OUT" "Open Anyway" "step 6 tells the user what to do when macOS blocks Beluga"
assert_contains "$(calls beluga)" "project add $TMP/home/dotfile" "step 7 adds the dotfile project"
assert_eq "$(cat "$TMP/home/.local/bin/beluga")" '#!/bin/sh
# Beluga CLI: runs the copy bundled in Beluga.app with the app'"'"'s own node.
APP="'"$TMP/home/Applications/Beluga.app"'/Contents"
exec "$APP/MacOS/node" "$APP/Resources/daemon/dist/cli.js" "$@"' "step 6 writes the beluga wrapper when it is missing"
assert_eq "$(stat -f %Lp "$TMP/home/.local/bin/beluga")" 755 "step 6 makes the wrapper executable (755)"
assert_eq "$(grep -cxF 'export PATH="$HOME/.local/bin:$PATH"' "$TMP/home/.zprofile")" 1 "step 6 adds ~/.local/bin to PATH in ~/.zprofile"
assert_eq "$(calls beluga | grep -E '^(mcp on|chat start)' | cut -d' ' -f1,2)" $'mcp on\nchat start' "step 8 turns on the external-agent listener, then starts the chat"
assert_contains "$(calls beluga)" "chat start dotfile " "step 8 starts a chat in the dotfile project"
assert_contains "$(cat "$TMP/home/state/chat.message")" "machine-setup" "step 8 tells the agent to use the machine-setup skill"
assert_contains "$OUT" "chat-123" "step 8 prints the chat id"
assert_contains "$OUT" "Beluga CLI" "step 8 tells the user to allow Beluga CLI"
assert_eq "$(print -r -- "$OUT" | grep -c SECRET)" 0 "the bootstrap prints no secret"

echo "bootstrap: a second run skips each step"
reset_calls
run_bootstrap
assert_exit "$RC" 0 "the second bootstrap succeeds"
assert_eq "$(print -r -- "$OUT" | grep -c 'Already done')" 8 "each of the 8 steps reports that it is already done"
assert_eq "$(calls curl)$(calls git)$(calls install)$(calls sudo)" "" "the second run downloads, clones and installs nothing"
assert_eq "$(calls xcode-select | grep -c install)" 0 "the second run does not install the command-line tools"
assert_eq "$(calls claude | grep -c 'auth login')" 0 "the second run does not start the Claude sign-in"
assert_eq "$(calls beluga | grep -cE 'project add|chat start')" 0 "the second run adds no project and starts no chat"
assert_eq "$(grep -c 'brew shellenv' "$TMP/home/.zprofile")" 1 "the second run does not add brew shellenv again"
assert_eq "$(grep -cF '.local/bin' "$TMP/home/.zprofile")" 1 "the second run does not add the ~/.local/bin line again"
assert_eq "$(calls beluga | grep -c '^mcp on')" 0 "the second run does not run beluga mcp on"
assert_contains "$OUT" "chat-123" "the second run prints the chat id of the first run"

echo "bootstrap: claude auth login gets the real terminal device, never /dev/tty"
for mode in tty pipe; do
  rm -f "$TMP/home/state/claude.auth" "$TMP/home/state/claude.stdin"
  run_in_terminal "$mode"
  assert_exit "$RC" 0 "the bootstrap succeeds when stdin is a $mode"
  assert_contains "$(cat "$TMP/home/state/claude.stdin" 2>/dev/null)" "/dev/ttys" "stdin is a $mode: claude auth login reads a real terminal device"
done

echo "bootstrap: a failed claude auth login stops with a clear message"
rm -f "$TMP/home/state/claude.auth"
touch "$TMP/home/state/claude.loginfail"
run_bootstrap
assert_exit "$RC" 1 "the bootstrap exits 1 when claude auth login fails"
assert_contains "$OUT" 'Run `claude auth login` in this terminal, then run the bootstrap again.' "the bootstrap tells the user to sign in by hand"
# The user signs in by hand. The next run skips the step.
touch "$TMP/home/state/claude.auth"
reset_calls
run_bootstrap
assert_exit "$RC" 0 "the next run succeeds after the sign-in by hand"
assert_contains "$OUT" "Already done: Claude Code is installed and signed in" "the next run skips the Claude step"
assert_eq "$(calls claude | grep -c 'auth login')" 0 "the next run does not start claude auth login"
rm -f "$TMP/home/state/claude.loginfail"

# run_1password_case <op script> [<op accounts>] — a fresh Mac with this fake op. Sets RC and OUT.
run_1password_case() {
  reset_home
  mkdir -p "$TMP/home/state"
  printf '%s\n' "$1" > "$TMP/home/state/op.script"
  [[ -z "${2:-}" ]] || printf '%s\n' "$2" > "$TMP/home/state/op.accounts"
  run_bootstrap
}

echo "bootstrap: 1Password signs in on the first try"
run_1password_case ok
assert_exit "$RC" 0 "the bootstrap succeeds"
assert_eq "$(cat "$TMP/home/state/op.count")" 1 "one op check is enough"
assert_eq "$(print -r -- "$OUT" | grep -c 'Press Enter')" 0 "no retry question after a sign-in on the first try"
assert_contains "$OUT" "1Password: signed in." "the step reports the sign-in"

echo "bootstrap: Ctrl+C during the op check skips the 1Password step"
run_1password_case ctrlc
assert_exit "$RC" 0 "the bootstrap continues after Ctrl+C"
assert_contains "$OUT" "Skipped: 1Password sign-in." "Ctrl+C skips the step"
assert_eq "$(cat "$TMP/home/state/op.count")" 1 "Ctrl+C stops the op checks"
assert_contains "$(calls beluga)" "chat start" "the next steps run after Ctrl+C"

echo "bootstrap: the 1Password step shows the op error and its hint"
run_1password_case "error initializing client: connecting to desktop app: read: connection reset"
assert_exit "$RC" 0 "the bootstrap continues when the terminal has no input"
assert_contains "$OUT" "[ERROR] 2026/12/09 10:00:00 error initializing client: connecting to desktop app" "the op error is not hidden"
assert_contains "$OUT" 'Hint: open 1Password > Settings > Developer and turn on "Integrate with 1Password CLI".' "the hint tells the user to turn on the CLI integration"
assert_contains "$OUT" "Skipped: 1Password sign-in." "no input skips the step"
run_1password_case "no account found for filter my.1password.com" $'{"url": "my.1password.eu"}\n{"url": "team.1password.com"}'
assert_contains "$OUT" 'Hint: run `op account list` and check the sign-in address (my.1password.com).' "the hint tells the user to check the account address"
assert_eq "$(print -r -- "$OUT" | grep -c SECRET)" 0 "the 1Password step prints no secret"

run_1password_case "No accounts configured for use with 1Password CLI."
assert_contains "$OUT" "Hint: macOS 27 can block the terminal from 1Password's data." "the hint explains the macOS 27 block for no accounts configured"
assert_contains "$OUT" "tccutil reset SystemPolicyAppData com.apple.Terminal" "the hint gives the tccutil command"
assert_contains "$OUT" "Data shared by 1Password" "the hint names the System Settings item"

echo "bootstrap: one account with another address counts as signed in"
run_1password_case $'no account found for filter my.1password.com\nok' '{"url": "my.1password.eu"}'
assert_exit "$RC" 0 "the bootstrap succeeds"
assert_contains "$OUT" "1Password: signed in." "op vault list with no --account is accepted for one account"
assert_eq "$(print -r -- "$OUT" | grep -c 'Press Enter')" 0 "no retry question when the one account works"

echo "bootstrap: the beluga wrapper and the external-agent listener"
# A user wrapper stays as it is.
reset_home
mkdir -p "$TMP/home/.local/bin"
printf '#!/bin/sh\n# user wrapper\nexec %s "$@"\n' "$LIB/beluga" > "$TMP/home/.local/bin/beluga"
chmod +x "$TMP/home/.local/bin/beluga"
before="$(cat "$TMP/home/.local/bin/beluga")"
run_bootstrap
assert_exit "$RC" 0 "the bootstrap succeeds with a user wrapper"
assert_eq "$(cat "$TMP/home/.local/bin/beluga")" "$before" "step 6 keeps a beluga wrapper that exists"
# The listener is on already: no mcp on, the chat starts.
rm -f "$TMP/home/.config/dotfile/setup-chat-id"
reset_calls
run_bootstrap
assert_exit "$RC" 0 "the bootstrap succeeds when the listener is on"
assert_eq "$(calls beluga | grep -c '^mcp on')" 0 "step 8 does not run mcp on when the listener is on"
assert_contains "$(calls beluga)" "chat start dotfile " "step 8 starts the chat when the listener is on"
# mcp on does not turn the listener on: stop with the output and the command to run by hand.
rm -f "$TMP/home/.config/dotfile/setup-chat-id" "$TMP/home/state/beluga.mcp"
touch "$TMP/home/state/beluga.mcpbroken"
run_bootstrap
assert_exit "$RC" 1 "the bootstrap stops when the listener stays off"
assert_contains "$OUT" "External agents: off" "step 8 shows the mcp status output"
assert_contains "$OUT" "$TMP/home/.local/bin/beluga mcp on" "step 8 gives the full command to run by hand"
rm -f "$TMP/home/state/beluga.mcpbroken"
# chat start still asks for mcp on: print the hint with the full wrapper path.
touch "$TMP/home/state/beluga.chatnolisten"
run_bootstrap
assert_exit "$RC" 1 "the bootstrap stops when chat start fails"
assert_contains "$OUT" "Beluga is not listening for agents. Run: beluga mcp on" "step 8 shows the chat start error"
assert_contains "$OUT" "Run $TMP/home/.local/bin/beluga mcp on, then run the bootstrap again." "step 8 prints the mcp on hint with the full wrapper path"
rm -f "$TMP/home/state/beluga.chatnolisten"

echo "bootstrap: --skip-1password skips the 1Password step"
reset_home
run_bootstrap --skip-1password
assert_exit "$RC" 0 "the bootstrap succeeds with --skip-1password"
assert_eq "$(calls op)" "" "--skip-1password does not call op"
assert_eq "$(calls install)" "beluga" "--skip-1password does not install 1Password"
assert_contains "$OUT" "Skipped: 1Password" "--skip-1password reports the skipped step"

echo "bootstrap: --dry-run changes nothing"
reset_home
before="$(tree_snapshot)"
run_bootstrap --dry-run
assert_exit "$RC" 0 "the dry run succeeds"
assert_eq "$(tree_snapshot)" "$before" "the dry run does not change the sandbox HOME"
assert_eq "$(cat "$TMP/home"/*.calls(N) < /dev/null)" "" "the dry run calls no command"
assert_eq "$(print -r -- "$OUT" | grep -cE '^[1-8]\. ')" 8 "the dry run prints the 8 steps"

echo "bootstrap: an unknown option fails"
reset_home
run_bootstrap --bogus
assert_exit "$RC" 2 "an unknown option exits 2"
assert_eq "$(tree_snapshot)" "." "an unknown option changes nothing"
test_summary
