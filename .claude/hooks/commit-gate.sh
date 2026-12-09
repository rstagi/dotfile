#!/bin/bash
# Commit gate: a Claude Code PreToolUse hook on Bash.
# It reads the `Verified-by:` trailer of each `git commit` message (CODING_STANDARDS.md -> Commit stamp).
#
# COMMIT_GATE_MODE:
#   off      do nothing.
#   observe  (default) never block. Append one JSON line to the log.
#   enforce  block (exit 2) a commit with no trailer, or with `none` and no `Unverified:` reason.
#            After 2 blocks in one session, allow the next commit and log it.
# COMMIT_GATE_LOG: the log file (default ~/.claude/logs/commit-gate.jsonl).
#
# When the hook cannot read the message, it logs `unknown` and does not block.
# The hook never runs tests or other slow commands.

MODE="${COMMIT_GATE_MODE:-observe}"
LOG="${COMMIT_GATE_LOG:-$HOME/.claude/logs/commit-gate.jsonl}"

main() {
  [[ "$MODE" == "off" ]] && exit 0
  case "$MODE" in observe|enforce) ;; *) MODE="observe" ;; esac

  local input command session cwd
  input="$(cat)"
  # Fast path: most Bash calls are not commits.
  [[ "$input" == *git* && "$input" == *commit* ]] || exit 0
  command="$(json_field "$input" '.tool_input.command')"
  session="$(json_field "$input" '.session_id')"
  cwd="$(json_field "$input" '.cwd')"
  [[ -n "$cwd" ]] || cwd="$PWD"
  [[ -n "$command" ]] || exit 0

  command -v python3 > /dev/null 2>&1 || exit 0
  COMMIT_GATE_CMD="$command" COMMIT_GATE_CWD="$cwd" COMMIT_GATE_SESSION="$session" \
    COMMIT_GATE_MODE="$MODE" COMMIT_GATE_LOG="$LOG" python3 -I -c "$GATE_PY"
}

# json_field <json> <jq-path>: print one string field, or nothing. Uses jq, else python3.
json_field() {
  if command -v jq > /dev/null 2>&1; then
    jq -r "$2 // empty" <<< "$1" 2> /dev/null
  elif command -v python3 > /dev/null 2>&1; then
    python3 -I -c '
import json, sys
try:
    value = json.loads(sys.stdin.read())
    for key in sys.argv[1].lstrip(".").split("."):
        value = value.get(key) if isinstance(value, dict) else None
    print(value if isinstance(value, str) else "", end="")
except Exception:
    pass
' "$2" <<< "$1"
  fi
}

read -r -d '' GATE_PY << 'PY'
import datetime, json, os, re, shlex, sys

SEPARATORS = {"&&", "||", ";", "|", "&", "\n", "(", ")"}
TRAILER = re.compile(r"^Verified-by:[ \t]*(.*?)[ \t]*$", re.M)
REASON = re.compile(r"^Unverified:[ \t]*\S", re.M)
ANSI_C = re.compile(r"\$'((?:[^'\\]|\\.)*)'")
HEREDOC = re.compile(r"<<-?[ \t]*(['\"]?)(\w+)\1[^\n]*\n(.*?)\n[ \t]*\2[ \t]*(?:\n|$)", re.S)

def main():
    command = os.environ["COMMIT_GATE_CMD"]
    cwd = os.environ["COMMIT_GATE_CWD"]
    tokens = tokenize(command)
    args = commit_args(tokens) if tokens is not None else None
    if tokens is not None and args is None:
        return 0  # Not a git commit.
    if tokens is None and not re.search(r"\bgit\b.*\bcommit\b", command):
        return 0
    message = read_message(command, args, cwd)
    trailer, would_block, reason = judge(message)
    return decide(trailer, would_block, reason, cwd)

def tokenize(command):
    command = ANSI_C.sub(lambda m: shlex.quote(decode_ansi_c(m.group(1))), command)
    try:
        lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
        lexer.whitespace_split = True
        lexer.commenters = ""
        return list(lexer)
    except ValueError:
        return None  # Unbalanced quotes, for example a heredoc with an apostrophe.

def decode_ansi_c(text):
    """Decode the body of a bash $'...' string, for example $'line 1\\nline 2'."""
    try:
        return text.encode("latin-1", "backslashreplace").decode("unicode_escape")
    except UnicodeDecodeError:
        return text

def commit_args(tokens):
    """Return the arguments after `git [opts] commit`, up to the next shell separator."""
    for i, token in enumerate(tokens):
        if token != "git" and not token.endswith("/git"):
            continue
        j = i + 1
        while j < len(tokens) and tokens[j].startswith("-"):
            j += 2 if tokens[j] in ("-C", "-c") else 1
        if j < len(tokens) and tokens[j] == "commit":
            args = []
            for token in tokens[j + 1:]:
                if token in SEPARATORS:
                    break
                args.append(token)
            return args
    return None

def read_message(command, args, cwd):
    """Return the commit message, or None when the hook cannot read it."""
    heredoc = HEREDOC.search(command)
    body = heredoc.group(3) if heredoc else None
    if args is None:
        return body
    parts, i = [], 0
    while i < len(args):
        arg, nxt = args[i], args[i + 1] if i + 1 < len(args) else None
        if arg in ("-m", "--message") or re.fullmatch(r"-[a-zA-Z]*m", arg):
            parts.append(nxt)
            i += 2
            continue
        if arg in ("-F", "--file"):
            return read_file(nxt, cwd, body)
        if arg.startswith("--file="):
            return read_file(arg.split("=", 1)[1], cwd, body)
        if re.fullmatch(r"-F.+", arg):
            return read_file(arg[2:], cwd, body)
        if arg.startswith("--message="):
            parts.append(arg.split("=", 1)[1])
        elif re.fullmatch(r"-m.+", arg):
            parts.append(arg[2:])
        i += 1
    if not parts:
        return body  # Editor, --no-edit or -C: readable only from a heredoc.
    if any(part is None or "$(" in part or "`" in part for part in parts):
        return body  # A command substitution, for example -m "$(cat <<'EOF' ... EOF)".
    return "\n\n".join(parts)

def read_file(path, cwd, body):
    if path is None:
        return None
    if path == "-":
        return body  # git commit -F - <<EOF
    try:
        with open(os.path.join(cwd, os.path.expanduser(path)), encoding="utf-8") as handle:
            return handle.read()
    except OSError:
        return None

def judge(message):
    if message is None:
        return "unknown", False, "message not readable"
    found = TRAILER.findall(message)
    if not found:
        return "missing", True, "no Verified-by trailer"
    value = found[-1]
    values = [v.strip().lower() for v in value.split(",")]
    if "none" in values and not REASON.search(message):
        return value, True, "Verified-by: none with no Unverified reason"
    return value, False, ""

def decide(trailer, would_block, reason, cwd):
    mode = os.environ["COMMIT_GATE_MODE"]
    session = os.environ.get("COMMIT_GATE_SESSION") or ""
    decision = "allow"
    if mode == "enforce" and would_block:
        decision = "bypass" if blocks_since_bypass(session) >= 2 else "block"
    record = {
        "time": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "mode": mode,
        "cwd": cwd,
        "session_id": session or None,
        "trailer": trailer,
        "would_block": would_block,
        "decision": decision,
    }
    if reason:
        record["reason"] = reason
    write_log(record)
    if decision == "block":
        sys.stderr.write(
            "Commit blocked by the commit gate: " + reason + ".\n"
            "End the commit message with a trailer: Verified-by: <verify|code-review|pr-review|tests|none>.\n"
            "Separate more than one value with commas. With `none`, add a line: Unverified: <reason>.\n"
            "Rule: ~/dotfile/CODING_STANDARDS.md -> Commit stamp.\n"
        )
        return 2
    return 0

def blocks_since_bypass(session):
    count = 0
    try:
        with open(os.environ["COMMIT_GATE_LOG"], encoding="utf-8") as handle:
            for line in handle:
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if (entry.get("session_id") or "") != session:
                    continue
                if entry.get("decision") == "block":
                    count += 1
                elif entry.get("decision") == "bypass":
                    count = 0
    except OSError:
        pass
    return count

def write_log(record):
    path = os.environ["COMMIT_GATE_LOG"]
    try:
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "a", encoding="utf-8") as handle:
            handle.write(json.dumps(record) + "\n")
    except OSError:
        pass

sys.exit(main())
PY

main "$@"
