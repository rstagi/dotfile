#!/bin/bash
# Stage 1 of the setup of a new Mac. Run it with:
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/rstagi/dotfile/main/bootstrap.sh)"
# "curl ... | bash" also works: then the questions read from the terminal device of this shell.
# It installs the minimum for an agent to do the rest: the command-line tools, Homebrew, this repo,
# 1Password, Claude Code and Beluga. Then it starts a Beluga chat that runs the machine-setup skill (stage 2).
# Each step skips when it is already done. Options: --dry-run, --skip-1password.
set -u

DOTFILE_REPO="https://github.com/rstagi/dotfile.git"
DOTFILE_DIR="${DOTFILE_DIR:-$HOME/dotfile}"
HOMEBREW_INSTALL_URL="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"
CLAUDE_INSTALL_URL="https://claude.ai/install.sh"
BREW_BIN="${BREW_BIN:-/opt/homebrew/bin/brew}"
OP_ACCOUNT="my.1password.com"
# Turn on the 1Password app integration for each op call. Without it, op can report "No accounts configured".
export OP_BIOMETRIC_UNLOCK_ENABLED=true
ONEPASSWORD_APP="${ONEPASSWORD_APP:-/Applications/1Password.app}"
BELUGA_APP="${BELUGA_APP:-/Applications/Beluga.app}"
# The beluga CLI wrapper. The app writes it on a working Mac. On a new Mac it can be missing.
BELUGA_WRAPPER="$HOME/.local/bin/beluga"
CHAT_ID_FILE="$HOME/.config/dotfile/setup-chat-id"
SETUP_MESSAGE="Set up this Mac. Use the machine-setup skill (.claude/skills/machine-setup/SKILL.md in this repo) and do the full setup. Ask me only for the things that the skill tells you to ask."
# shellcheck disable=SC2016 # The usage text shows the command as the user types it.
USAGE='Usage: bash -c "$(curl -fsSL https://raw.githubusercontent.com/rstagi/dotfile/main/bootstrap.sh)" bootstrap [--dry-run] [--skip-1password]
       ./bootstrap.sh [--dry-run] [--skip-1password]'
# Tests set BOOTSTRAP_TTY to give the interactive tools a fixed input. See run_interactive.
TTY_OVERRIDE="${BOOTSTRAP_TTY:-}"
POLL_SECONDS="${BOOTSTRAP_POLL_SECONDS:-5}"
# 0 means no limit. Tests set a limit, so a broken fake cannot make the test hang.
MAX_POLLS="${BOOTSTRAP_MAX_POLLS:-0}"
STEP_COUNT=8
DRY_RUN=false
SKIP_1PASSWORD=false

main() {
  parse_arguments "$@" || return 2
  if [ "$DRY_RUN" = true ]; then
    print_plan
    return 0
  fi
  export PATH="$HOME/.local/bin:$PATH"
  step 1 "Xcode command-line tools" install_command_line_tools || return 1
  step 2 "Homebrew" install_homebrew || return 1
  step 3 "dotfile repo in $DOTFILE_DIR" clone_dotfile || return 1
  step 4 "1Password sign-in" sign_in_1password || return 1
  step 5 "Claude Code CLI and sign-in" install_claude_code || return 1
  step 6 "Beluga" start_beluga || return 1
  step 7 "Beluga project for $DOTFILE_DIR" add_beluga_project || return 1
  step 8 "Beluga setup chat" start_setup_chat || return 1
  echo
  echo "Stage 1 is done. Follow the setup chat in Beluga."
}

parse_arguments() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --dry-run) DRY_RUN=true ;;
      --skip-1password) SKIP_1PASSWORD=true ;;
      -h|--help)
        echo "$USAGE"
        exit 0
        ;;
      *)
        echo "bootstrap: unknown option '$arg'." >&2
        echo "$USAGE" >&2
        return 1
        ;;
    esac
  done
}

# print_plan — print the steps. Run no command.
print_plan() {
  echo "bootstrap.sh --dry-run: the steps below. Each step skips when it is already done. Nothing changes."
  echo "1. Xcode command-line tools: xcode-select --install, then wait until xcode-select -p works"
  echo "2. Homebrew: sudo -v (your password, one time), the Homebrew install script, brew shellenv in ~/.zprofile"
  echo "3. dotfile repo: git clone $DOTFILE_REPO $DOTFILE_DIR"
  if [ "$SKIP_1PASSWORD" = true ]; then
    echo "4. 1Password: skipped (--skip-1password)"
  else
    echo "4. 1Password: $DOTFILE_DIR/install.sh 1password, open 1Password, check op vault list --account $OP_ACCOUNT on this terminal (on a failure: the op error and a hint, Enter tries again, Ctrl+C skips)"
  fi
  echo "5. Claude Code: curl -fsSL $CLAUDE_INSTALL_URL | bash, then claude auth login"
  echo "6. Beluga: $DOTFILE_DIR/install.sh beluga, open $BELUGA_APP, wait until beluga status reports that it runs;"
  echo "   write $BELUGA_WRAPPER when it is missing; add ~/.local/bin to PATH in ~/.zprofile"
  echo "7. Beluga project: beluga project add $DOTFILE_DIR"
  echo "8. Setup chat: beluga mcp on when beluga mcp status is not on (the listener for external agents), then"
  echo "   beluga chat start <project> \"$SETUP_MESSAGE\""
}

# step <number> <title> <function> — print the step title, then run the function.
step() {
  echo
  echo "== $1/$STEP_COUNT $2 =="
  "$3"
}

already_done() {
  echo "Already done: $1"
}

# 1. The command-line tools supply git and the compilers. xcode-select --install opens a dialog.
install_command_line_tools() {
  if xcode-select -p > /dev/null 2>&1; then
    already_done "the command-line tools are installed"
    return 0
  fi
  xcode-select --install > /dev/null 2>&1 < /dev/null
  echo "Click Install in the dialog that macOS shows. The script waits until the install is done."
  wait_until xcode-select -p || die "the command-line tools are not installed"
}

# 2. Homebrew asks for the password through sudo. Ask for it here one time, then run the install with no questions.
install_homebrew() {
  local brew_cmd
  if brew_cmd="$(command -v brew)" || { [ -x "$BREW_BIN" ] && brew_cmd="$BREW_BIN"; }; then
    already_done "Homebrew is installed"
  else
    echo "Homebrew needs your Mac password one time."
    run_interactive sudo -v || die "sudo did not get the password"
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL "$HOMEBREW_INSTALL_URL")" < /dev/null || die "the Homebrew install failed"
    brew_cmd="$BREW_BIN"
  fi
  append_line "eval \"\$($BREW_BIN shellenv)\"" "$HOME/.zprofile"
  eval "$("$brew_cmd" shellenv)"
}

# 3. Clone over HTTPS: the SSH key comes later, from 1Password.
clone_dotfile() {
  if [ -d "$DOTFILE_DIR" ]; then
    already_done "$DOTFILE_DIR exists"
    return 0
  fi
  git clone "$DOTFILE_REPO" "$DOTFILE_DIR" < /dev/null || die "git clone failed"
}

# 4. The MCP keys of claude-config come from 1Password (vault "Remote Agents").
# op uses the desktop app: the app asks the user to authorize this terminal. Thus each op check is
# attached to the terminal and shows the op errors. After a failure, Enter tries again and Ctrl+C skips the step.
sign_in_1password() {
  local error_file
  if [ "$SKIP_1PASSWORD" = true ]; then
    echo "Skipped: 1Password (--skip-1password). The setup agent asks you to sign in later."
    return 0
  fi
  error_file="$(mktemp)"
  if command -v op > /dev/null; then
    echo "Checking the 1Password CLI. If 1Password asks to authorize this terminal, click Authorize."
    if op_signed_in "$error_file"; then
      rm -f "$error_file"
      already_done "op is signed in to $OP_ACCOUNT"
      return 0
    fi
  fi
  if [ ! -d "$ONEPASSWORD_APP" ] || ! command -v op > /dev/null; then
    "$DOTFILE_DIR/install.sh" 1password < /dev/null || die "the 1Password install failed"
  fi
  open "$ONEPASSWORD_APP"
  echo "Do these steps in 1Password:"
  echo "  1. Sign in to your account ($OP_ACCOUNT)."
  echo "  2. Open Settings > Developer. Turn on \"Integrate with 1Password CLI\"."
  echo "  3. Optional: on the same page, turn on the SSH agent."
  echo "  4. When 1Password asks to authorize this terminal, click Authorize."
  if retry_until_signed_in "$error_file"; then
    echo "1Password: signed in."
  else
    echo "Skipped: 1Password sign-in. The setup agent asks you to sign in later."
  fi
  rm -f "$error_file"
}

# 5. The official install script puts claude in ~/.local/bin. main puts that folder on PATH.
install_claude_code() {
  local did=false
  if ! command -v claude > /dev/null; then
    curl -fsSL "$CLAUDE_INSTALL_URL" | bash || die "the Claude Code install failed"
    command -v claude > /dev/null || die "claude is not in ~/.local/bin after the install"
    did=true
  fi
  if ! claude_signed_in; then
    echo "Sign in to Claude in the browser window that opens."
    if ! run_interactive claude auth login || ! claude_signed_in; then
      die "Run \`claude auth login\` in this terminal, then run the bootstrap again."
    fi
    did=true
  fi
  [ "$did" = true ] || already_done "Claude Code is installed and signed in"
}

# 6. install.sh beluga downloads the app. Then the step makes sure that new shells find beluga and claude.
start_beluga() {
  if [ -d "$BELUGA_APP" ] && beluga_running; then
    already_done "Beluga runs"
  else
    if [ ! -d "$BELUGA_APP" ]; then
      "$DOTFILE_DIR/install.sh" beluga < /dev/null || die "the Beluga install failed"
    fi
    open "$BELUGA_APP"
    echo "Beluga opens. Do these steps:"
    echo "  1. If macOS blocks Beluga, open System Settings > Privacy & Security and click Open Anyway."
    echo "  2. Finish the first run of Beluga."
    echo "The script waits until Beluga runs."
    wait_until beluga_running || die "Beluga does not run. Open it, then run this script again"
  fi
  write_beluga_wrapper
  # shellcheck disable=SC2016 # Write the line for the next shell.
  append_line 'export PATH="$HOME/.local/bin:$PATH"' "$HOME/.zprofile"
}

# write_beluga_wrapper — write the beluga CLI wrapper when it is missing. Keep a wrapper that exists.
write_beluga_wrapper() {
  [ -e "$BELUGA_WRAPPER" ] && return 0
  mkdir -p "$(dirname "$BELUGA_WRAPPER")"
  cat > "$BELUGA_WRAPPER" <<EOF
#!/bin/sh
# Beluga CLI: runs the copy bundled in Beluga.app with the app's own node.
APP="$BELUGA_APP/Contents"
exec "\$APP/MacOS/node" "\$APP/Resources/daemon/dist/cli.js" "\$@"
EOF
  chmod 755 "$BELUGA_WRAPPER"
  echo "Wrote the beluga CLI wrapper: $BELUGA_WRAPPER"
}

# 7. Beluga runs the setup agent in the dotfile project.
add_beluga_project() {
  if [ -n "$(dotfile_project)" ]; then
    already_done "Beluga has the project $(dotfile_project)"
    return 0
  fi
  beluga_cli project add "$DOTFILE_DIR" < /dev/null || die "beluga project add failed"
  [ -n "$(dotfile_project)" ] || die "Beluga does not list $DOTFILE_DIR as a project"
}

# 8. Start the stage 2 chat one time. Its id stays in CHAT_ID_FILE.
start_setup_chat() {
  local project chat_id error_file
  if [ -s "$CHAT_ID_FILE" ]; then
    already_done "the setup chat $(cat "$CHAT_ID_FILE") exists (delete $CHAT_ID_FILE to start a new chat)"
    return 0
  fi
  project="$(dotfile_project)"
  turn_on_beluga_mcp
  echo "Beluga asks one time to allow \"Beluga CLI\". Click Allow."
  error_file="$(mktemp)"
  if ! chat_id="$(beluga_cli chat start "$project" "$SETUP_MESSAGE" 2> "$error_file" < /dev/null)"; then
    cat "$error_file" >&2
    if grep -q 'mcp on' "$error_file"; then
      rm -f "$error_file"
      die "Run $BELUGA_WRAPPER mcp on, then run the bootstrap again."
    fi
    rm -f "$error_file"
    die "beluga chat start failed. Click Allow in Beluga, then run this script again"
  fi
  rm -f "$error_file"
  mkdir -p "$(dirname "$CHAT_ID_FILE")"
  printf '%s\n' "$chat_id" > "$CHAT_ID_FILE"
  echo "Setup chat: $chat_id"
  echo "Open Beluga and follow the chat. The agent asks you when it needs you."
}

# turn_on_beluga_mcp — beluga chat needs the listener for external agents. It is off until beluga mcp on.
# beluga mcp on stays on across restarts.
turn_on_beluga_mcp() {
  local output
  beluga_mcp_on && return 0
  echo "Turning on the Beluga listener for external agents: beluga mcp on"
  output="$(beluga_cli mcp on 2>&1 < /dev/null)"
  if ! wait_until beluga_mcp_on; then
    [ -z "$output" ] || echo "$output"
    beluga_cli mcp status 2>&1 < /dev/null
    die "the Beluga listener for external agents is off. Run $BELUGA_WRAPPER mcp on, then run the bootstrap again."
  fi
}

beluga_mcp_on() {
  beluga_cli mcp status 2>/dev/null < /dev/null | grep -q '^External agents: on'
}

# run_interactive <command...> — run a command that reads the keyboard.
# Never give it /dev/tty: Bun and Node tools (claude) watch stdin with kqueue, and macOS kqueue
# fails on the /dev/tty alias (EINVAL). Use stdin when it is a terminal (bash -c "$(curl ...)").
# Else (curl | bash) use the real terminal device of this shell, then fd 2, then /dev/null.
run_interactive() {
  local device
  if [ -n "$TTY_OVERRIDE" ]; then
    "$@" < "$TTY_OVERRIDE"
  elif [ -t 0 ]; then
    "$@"
  elif device="$(terminal_device)"; then
    "$@" < "$device"
  elif [ -t 2 ]; then
    "$@" 0<&2
  else
    "$@" < /dev/null
  fi
}

# terminal_device — print the real terminal device of this shell, for example /dev/ttys003. Fail when it has none.
terminal_device() {
  local name
  name="$(ps -o tty= -p $$ 2>/dev/null | tr -d ' ')"
  case "$name" in
    "" | "?" | "??") return 1 ;;
  esac
  [ -c "/dev/$name" ] || return 1
  echo "/dev/$name"
}

# wait_until <command...> — run the command each POLL_SECONDS until it succeeds. Ctrl+C stops the script.
wait_until() {
  local polls=0
  until "$@" > /dev/null 2>&1 < /dev/null; do
    polls=$((polls + 1))
    if [ "$MAX_POLLS" -gt 0 ] && [ "$polls" -ge "$MAX_POLLS" ]; then
      return 1
    fi
    sleep "$POLL_SECONDS"
  done
}

# retry_until_signed_in <error file> — check the op sign-in until it works. After each failure, show the
# last op error and a hint, then wait for Enter. Return 1 when the user presses Ctrl+C or the terminal has no input.
retry_until_signed_in() {
  local error_file=$1 skipped=false
  trap 'skipped=true' INT
  until op_signed_in "$error_file"; do
    [ "$skipped" = false ] || break
    explain_op_error "$error_file"
    echo "Press Enter to try again, or Ctrl+C to skip this step."
    run_interactive read -r _ || skipped=true
    [ "$skipped" = false ] || break
  done
  trap - INT
  [ "$skipped" = false ]
}

# op_signed_in <error file> — succeed when op can list the vaults. Show the op errors and keep them in <error file>.
# Some Macs list the account by another address: also accept one account and op vault list with no --account.
op_signed_in() {
  : > "$1"
  run_op "$1" op vault list --account "$OP_ACCOUNT" && return 0
  [ "$(op account list --format=json 2>/dev/null < /dev/null | grep -c '"url"')" -eq 1 ] || return 1
  run_op "$1" op vault list
}

# run_op <error file> <op command...> — run op on the terminal. Hide the vault list. Show stderr and add it to <error file>.
run_op() {
  local error_file=$1 rc part
  shift
  part="$(mktemp)"
  run_interactive "$@" > /dev/null 2> "$part"
  rc=$?
  cat "$part" >&2
  cat "$part" >> "$error_file"
  rm -f "$part"
  return "$rc"
}

# explain_op_error <error file> — print the last op error line and a hint for a known error. op errors hold no secret.
explain_op_error() {
  local line
  line="$(grep -i 'error' "$1" | tail -n 1)"
  [ -n "$line" ] || line="$(tail -n 1 "$1")"
  echo "1Password CLI: the check failed. Last op error: ${line:-none}"
  case "$line" in
    *"authorization timeout"* | *"authorization prompt dismissed"*)
      echo "Hint: click Authorize in the 1Password window that asks about this terminal." ;;
    *"No accounts configured"*)
      echo "Hint: macOS 27 can block the terminal from 1Password's data. Run"
      echo "  tccutil reset SystemPolicyAppData com.apple.Terminal"
      echo "(or the bundle id of your terminal), quit and reopen the terminal, run the bootstrap again, and click Allow"
      echo "when macOS asks. Or search System Settings for \"Data shared by 1Password\" and turn it on for your terminal."
      echo "Hint: also check that 1Password > Settings > Developer > \"Integrate with 1Password CLI\" is on." ;;
    *"connecting to desktop app"* | *"integration"*)
      echo "Hint: open 1Password > Settings > Developer and turn on \"Integrate with 1Password CLI\"." ;;
    *"account"*"not found"* | *"no account found"* | *"found no accounts"*)
      echo "Hint: run \`op account list\` and check the sign-in address ($OP_ACCOUNT)." ;;
  esac
}

claude_signed_in() {
  claude auth status 2>/dev/null < /dev/null | grep -q '"loggedIn": *true'
}

beluga_running() {
  beluga_cli status --json 2>/dev/null < /dev/null | grep -q '"running": *true'
}

# beluga_cli <argument...> — run the beluga CLI. Before the first run of the app, use the copy in Beluga.app.
beluga_cli() {
  if command -v beluga > /dev/null; then
    beluga "$@"
  elif [ -x "$BELUGA_APP/Contents/MacOS/node" ]; then
    "$BELUGA_APP/Contents/MacOS/node" "$BELUGA_APP/Contents/Resources/daemon/dist/cli.js" "$@"
  else
    return 127
  fi
}

# dotfile_project — print the name of the Beluga project in DOTFILE_DIR. Print nothing when there is none.
# beluga project list prints "<name> <folder> ...". The folder can start with ~.
dotfile_project() {
  local shown="$DOTFILE_DIR"
  case "$DOTFILE_DIR" in "$HOME"/*) shown="~${DOTFILE_DIR#"$HOME"}" ;; esac
  beluga_cli project list 2>/dev/null < /dev/null | awk -v a="$shown" -v b="$DOTFILE_DIR" '$2 == a || $2 == b { print $1; exit }'
}

# append_line <line> <file> — the same rule as in install.sh: add <line> only when <file> does not have it.
append_line() {
  grep -qxF -- "$1" "$2" 2>/dev/null && return 0
  if [ -s "$2" ] && [ -n "$(tail -c 1 "$2")" ]; then
    echo >> "$2"
  fi
  printf '%s\n' "$1" >> "$2"
}

die() {
  echo "bootstrap: $1" >&2
  exit 1
}

main "$@"
