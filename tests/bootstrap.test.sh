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
  *Beluga*) mkdir -p \"\$HOME/.local/bin\" && cp '$LIB/beluga' \"\$HOME/.local/bin/beluga\" && touch \"\$HOME/state/beluga.running\" ;;
esac"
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
# The fake op succeeds from call number $(cat $HOME/state/op.after) on. It prints a fake secret: it must not show.
fake "$LIB" op '
count=$(( $(cat "$HOME/state/op.count" 2>/dev/null || echo 0) + 1 ))
echo "$count" > "$HOME/state/op.count"
[ "$count" -ge "$(cat "$HOME/state/op.after" 2>/dev/null || echo 1)" ] || exit 1
echo "SECRET-vault"'
fake "$LIB" beluga '
case "$1 $2" in
  "status --json") if [ -f "$HOME/state/beluga.running" ]; then echo "{\"running\": true}"; else echo "{\"running\": false}"; exit 1; fi ;;
  "project list") cat "$HOME/state/beluga.projects" 2>/dev/null ;;
  "project add") printf "%-20s %s  (0 worktrees)\n" "$(basename "$3")" "$(printf "%s" "$3" | sed "s|^$HOME|~|")" >> "$HOME/state/beluga.projects" ;;
  "chat start") printf "%s\n" "$4" > "$HOME/state/chat.message"; echo "chat-123" ;;
esac'

# reset_home — make a new empty sandbox HOME: a fresh Mac.
reset_home() {
  rm -rf "$TMP/home"
  mkdir -p "$TMP/home"
}
calls() { cat "$TMP/home/$1.calls" 2>/dev/null; }
reset_calls() { rm -f "$TMP/home"/*.calls(N); }

# run_bootstrap [<argument>...] — run bootstrap.sh in the sandbox HOME. Sets RC and OUT.
run_bootstrap() {
  local home="$TMP/home"
  env -i HOME="$home" PATH="$FAKE:$SYSTEM_PATH" BREW_BIN="$home/homebrew/bin/brew" BREW_BIN_DIR="$home/homebrew/bin" \
    BELUGA_APP="$home/Applications/Beluga.app" ONEPASSWORD_APP="$home/Applications/1Password.app" \
    BOOTSTRAP_POLL_SECONDS=0 BOOTSTRAP_MAX_POLLS=20 BOOTSTRAP_TTY=/dev/null \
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
mkdir -p "$TMP/home/state" && echo 3 > "$TMP/home/state/op.after"
run_bootstrap
assert_exit "$RC" 0 "the bootstrap succeeds"
assert_contains "$(calls xcode-select)" "--install" "step 1 installs the command-line tools"
assert_eq "$(calls sudo)" "-v" "step 2 asks for the password one time, before the Homebrew install"
assert_contains "$(calls curl)" "Homebrew/install" "step 2 runs the Homebrew install script"
assert_eq "$(grep -c 'brew shellenv' "$TMP/home/.zprofile")" 1 "step 2 adds brew shellenv to ~/.zprofile"
assert_eq "$(calls git)" "clone https://github.com/rstagi/dotfile.git $TMP/home/dotfile" "step 3 clones the dotfile repo over HTTPS"
assert_eq "$(calls install)" $'1password\nbeluga' "steps 4 and 6 use install.sh for 1Password and Beluga"
assert_eq "$(cat "$TMP/home/state/op.count")" 3 "step 4 waits until op vault list succeeds"
assert_contains "$(calls op)" "vault list --account my.1password.com" "step 4 checks the my.1password.com account"
assert_contains "$OUT" "Integrate with 1Password CLI" "step 4 tells the user to turn on the CLI integration"
assert_contains "$(calls open)" "1Password.app" "step 4 opens 1Password"
assert_contains "$(calls curl)" "https://claude.ai/install.sh" "step 5 installs the Claude Code CLI"
assert_contains "$(calls claude)" "auth login" "step 5 starts the Claude sign-in"
assert_contains "$(calls open)" "Beluga.app" "step 6 opens Beluga"
assert_contains "$OUT" "Open Anyway" "step 6 tells the user what to do when macOS blocks Beluga"
assert_contains "$(calls beluga)" "project add $TMP/home/dotfile" "step 7 adds the dotfile project"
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
