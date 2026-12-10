#!/bin/bash

# Global variables
# Packages with an install step in this file. The Brewfile holds the plain apps and CLI tools.
CONFIGURED_PACKAGES=("zsh" "fzf" "python" "node" "gh" "rust" "terraform" "gcloud" "docker" "tmux" "neovim" "1password" "tailscale" "claude-code" "claude-config" "grok" "beluga" "runcat")
PREREQUISITE_FORMULAE=(openssl readline sqlite3 xz zlib graphviz jq git tree ack fzf shellcheck trash-cli font-jetbrains-mono-nerd-font)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
# Use the Brewfile next to this script. A piped install (curl | bash) uses the cloned repo.
BREWFILE="$SCRIPT_DIR/Brewfile"
[ -f "$BREWFILE" ] || BREWFILE="$HOME/dotfile/Brewfile"
BELUGA_APP="${BELUGA_APP:-/Applications/Beluga.app}"
BELUGA_RELEASE_API="https://api.github.com/repos/beluga-labs/beluga/releases/latest"
# RunCat and RunCat Neo come from the App Store (sandboxed). The runcat step adds the runner of assets/runcat/ratel
# to the container of RunCat Neo when it is installed, else to the container of RunCat.
RUNCAT_APP="${RUNCAT_APP:-/Applications/RunCat.app}"
RUNCAT_SUPPORT="$HOME/Library/Containers/com.kyome.RunCat/Data/Library/Application Support/RunCat"
RUNCAT_NEO_APP="${RUNCAT_NEO_APP:-/Applications/RunCatNeo.app}"
RUNCAT_NEO_SUPPORT="$HOME/Library/Containers/com.kyome.Neo.RunCat/Data/Library/Application Support/RunCatNeo"
RUNCAT_ASSETS="$HOME/dotfile/assets/runcat/ratel"
# MCP servers for Claude Code and Codex: "<name>|<http|stdio>|<url or command>|<auth>|<1Password ref>|<key env var>".
# <auth> is key, oauth or none. A key server gets its key as a literal Bearer header (http) or as the
# last command argument (stdio): agents do not inherit shell secrets. The key env var wins over 1Password.
# Prefer http: agents do not have the nvm folder of npx on PATH.
# An oauth server that does not register clients uses the last two fields for "<client id>|<callback port>".
# That client belongs to Claude Code, so Codex does not get the server. Codex gets Slack from CODEX_SLACK_PLUGIN.
MCP_SERVERS=(
  "context7|http|https://mcp.context7.com/mcp|key|op://Remote Agents/Context7 API Key/credential|"
  "parallel-search|http|https://search.parallel.ai/mcp|key|op://Remote Agents/Parallel API Key/credential|PARALLEL_API_KEY"
  "agentweb|http|https://mcp.agentweb.us/mcp|key|op://Remote Agents/AgentWeb API Key/credential|AW_API_KEY"
  "notion|http|https://mcp.notion.com/mcp|oauth||"
  "granola|http|https://mcp.granola.ai/mcp|oauth||"
  "posthog|http|https://mcp.posthog.com/mcp|oauth||"
  "ratel|http|https://app.ratel.sh/api/mcp|oauth||"
  "ratel-admin|http|https://app.ratel.sh/api/admin/mcp|oauth||"
  "datadog|http|https://mcp.datadoghq.eu/v1/mcp?toolsets=all|oauth||"
  # The public client of the Slack plugin for Claude Code: https://docs.slack.dev/ai/slack-mcp-server/connect-to-claude
  "slack|http|https://mcp.slack.com/mcp|oauth|1601185624273.8899143856786|3118"
  "vibeflow|http|https://tool.vibeflow.ai/mcp|oauth||"
  "browseros-neo|http|http://127.0.0.1:9010/mcp|none||"
  "openaiDeveloperDocs|http|https://developers.openai.com/mcp|none||"
)
CODEX_SLACK_PLUGIN="slack@openai-curated-remote"
CODEX_SLACK_PLUGIN_DIR="$HOME/.codex/plugins/cache/openai-curated-remote/slack"
# Config links that --check reads: "<path in ~/dotfile>|<link path in ~>".
CONFIG_LINKS=(".zshrc|.zshrc" ".gitconfig|.gitconfig" "nvim|.config/nvim" "CLAUDE_GLOBAL.md|.claude/CLAUDE.md" ".claude/skills|.claude/skills" "AGENTS_GLOBAL.md|.codex/AGENTS.md")
OP_ACCOUNT="my.1password.com"
# op reads the MCP keys (configure_mcp_servers) and checks the sign-in (--check) through the 1Password app integration.
export OP_BIOMETRIC_UNLOCK_ENABLED=true
REQUESTED_PACKAGES=()
INTERACTIVE_MODE=true
DRY_RUN=false
CHECK_MODE=false
gcloud_installed=false
# Package mode: one "ok|skipped|failed <package>[: <reason>]" line per requested package.
PACKAGE_RESULTS=()
# An install step sets these to give the reason of a skip or a failure.
PACKAGE_SKIP_REASON=""
PACKAGE_FAIL_REASON=""
CHECK_MISSING=false

# Main execution logic
main() {
  parse_arguments "$@"

  if [ "$CHECK_MODE" = true ]; then
    check_install
    return
  fi

  if [ "$DRY_RUN" = true ]; then
    echo "=== DRY RUN: Would install prerequisites and core setup ==="
    echo "  $(brew_upgrade_plan)"
    echo "=== DRY RUN: Would install requested packages ==="
    for package in "${REQUESTED_PACKAGES[@]}"; do
      preview_package "$package"
    done
    echo "Done!"
    return 0
  fi

  install_prerequisites
  setup_core

  if [ "$INTERACTIVE_MODE" = true ]; then
    install_all
    echo "Done!"
    return 0
  fi

  echo "=== Installing requested packages ==="
  # A failed package does not stop the install of the other packages.
  for package in "${REQUESTED_PACKAGES[@]}"; do
    install_requested "$package"
  done
  print_summary
}

# Parse command line arguments
parse_arguments() {
  if [ $# -eq 0 ]; then
    INTERACTIVE_MODE=true
    return
  fi

  INTERACTIVE_MODE=false

  for arg in "$@"; do
    case $arg in
      --list)
        echo "Available packages:"
        available_packages
        exit 0
        ;;
      --help|-h)
        echo "Usage: $0 [package1] [package2] ... [packageN]"
        echo "       $0 --list"
        echo "       $0 --dry-run [package1] [package2] ... [packageN]"
        echo "       $0 --check   (read-only: print ok or missing for each item, exit 1 when an item is missing)"
        echo ""
        echo "Available packages:"
        available_packages
        exit 0
        ;;
      --dry-run)
        DRY_RUN=true
        ;;
      --check)
        CHECK_MODE=true
        ;;
      *)
        REQUESTED_PACKAGES+=("$arg")
        ;;
    esac
  done

  # Validate requested packages
  for package in "${REQUESTED_PACKAGES[@]}"; do
    if ! available_packages | grep -qxF -- "$package"; then
      echo "Error: Unknown package '$package'"
      echo "Use --list to see available packages"
      exit 1
    fi
  done
}

# available_packages — print the name of each Brewfile entry, then each configured package.
available_packages() {
  brewfile_entries | cut -d' ' -f1
  printf '%s\n' "${CONFIGURED_PACKAGES[@]}"
}

# brewfile_entries — print "<name> <cask|brew> <brew name>" for each cask and brew line of the Brewfile.
# <name> is the last part of the brew name: "oven-sh/bun/bun" has the name "bun".
brewfile_entries() {
  local kind ref
  [ -f "$BREWFILE" ] || return 0
  sed -nE 's/^(brew|cask) "([^"]+)".*/\1 \2/p' "$BREWFILE" | while read -r kind ref; do
    echo "${ref##*/} $kind $ref"
  done
}

# brewfile_entry <name> — print "<cask|brew> <brew name>" of the Brewfile entry <name>. Fail when there is no entry.
brewfile_entry() {
  brewfile_entries | awk -v name="$1" '$1 == name { print $2, $3; found = 1 } END { exit !found }'
}

# Only the full interactive install upgrades every brew formula.
brew_upgrade_plan() {
  if [ "$INTERACTIVE_MODE" = true ]; then
    echo "Run brew update && brew upgrade (full install)"
  else
    echo "Skip the global brew upgrade (package install)"
  fi
}

# preview_package <package> — print the steps of <package> and of its dependencies. Change nothing.
preview_package() {
  local package=$1 dep entry
  echo "Would install: $package"
  for dep in $(get_dependencies "$package"); do
    preview_package "$dep"
  done
  if entry="$(brewfile_entry "$package")"; then
    case "$entry" in
      cask\ *) echo "  brew install --cask ${entry#cask }" ;;
      *) echo "  brew install ${entry#brew }" ;;
    esac
    return 0
  fi
  case "$package" in
    zsh) echo "  brew install zsh zsh-syntax-highlighting starship zoxide; link ~/.zshrc" ;;
    fzf) echo "  Run the fzf install script (key bindings and completion)" ;;
    python) echo "  brew install pyenv pipx; pyenv install -s 3; add .zshrc_python_ext" ;;
    node) echo "  brew install nvm; nvm install --latest; npm install --global yarn; add .zshrc_node_ext" ;;
    gh) echo "  brew install gh; write the zsh completion" ;;
    rust)
      echo "  brew install rustup (skipped when rustup is on PATH)"
      echo "  rustup default stable"
      ;;
    terraform) echo "  brew install hashicorp/tap/terraform; add .zshrc_terraform_ext" ;;
    gcloud) echo "  brew install --cask gcloud-cli; add .zshrc_gcloud_ext; gcloud auth login" ;;
    docker) echo "  brew install --cask orbstack; add .zshrc_docker_ext" ;;
    tmux) echo "  brew install tmux; clone tpm; link ~/.tmux.conf" ;;
    neovim) echo "  brew install neovim; link ~/.config/nvim; add .zshrc_vim_ext" ;;
    1password) echo "  brew install --cask 1password 1password-cli" ;;
    tailscale) echo "  brew install --cask tailscale-app; tailscale set --accept-dns=false" ;;
    claude-code) echo "  curl -fsSL https://claude.ai/install.sh | bash (skipped when claude is on PATH)" ;;
    claude-config)
      echo "  Link ~/.claude/{agents,skills,CLAUDE.md}, ~/.codex/AGENTS.md and ~/.grok/AGENTS.md"
      echo "  Share the agent skills; add each MCP server of MCP_SERVERS to Claude Code and Codex"
      ;;
    grok) echo "  curl -fsSL https://x.ai/cli/install.sh | bash (skipped when grok is on PATH)" ;;
    beluga)
      echo "  Skip when $BELUGA_APP exists"
      echo "  Download the latest Beluga_<version>_aarch64.dmg from github.com/beluga-labs/beluga"
      echo "  Copy Beluga.app to $BELUGA_APP; remove the quarantine attribute"
      ;;
    runcat)
      echo "  Skip when $RUNCAT_NEO_APP and $RUNCAT_APP are missing (install RunCat Neo or RunCat from the App Store)"
      echo "  RunCat Neo: quit it; copy the ratel frames as frame-N.png; add the runner to CUSTOM_RUNNERS.json (jq)"
      echo "    defaults write com.kyome.Neo.RunCat RUNNER_ID <id>; open -a RunCatNeo"
      echo "  RunCat: quit it; copy the ratel frames into its container; add the runner to custom_runners.json (jq)"
      echo "    defaults write com.kyome.RunCat runnerId <id>; open -a RunCat"
      ;;
  esac
}

# check_install — read-only. Print "ok <group> <item>" or "missing <group> <item>" for each Brewfile entry,
# configured package, config link, Claude Code and Codex MCP server, and the 1Password sign-in.
# Return 1 when an item is missing. Never print a key.
check_install() {
  local name kind ref package pair entry codex_config="$HOME/.codex/config.toml"
  CHECK_MISSING=false
  # The MCP checks run claude.
  add_local_bin_to_path
  # One brew list for all items. Each check reads this copy.
  BREW_LIST_CACHE="$(command -v brew > /dev/null && brew list 2>/dev/null)"
  while read -r name kind ref; do
    check_item brewfile "$name" is_already_installed "$ref"
  done < <(brewfile_entries)
  for package in "${CONFIGURED_PACKAGES[@]}"; do
    check_item package "$package" package_present "$package"
  done
  for pair in "${CONFIG_LINKS[@]}"; do
    # shellcheck disable=SC2088 # The label shows ~ on purpose.
    check_item link "~/${pair#*|}" test "$HOME/${pair#*|}" -ef "$HOME/dotfile/${pair%%|*}"
  done
  for entry in "${MCP_SERVERS[@]}"; do
    name="${entry%%|*}"
    check_item mcp-claude "$name" claude mcp get "$name"
    codex_supports_mcp "$entry" || continue
    check_item mcp-codex "$name" grep -qxF "[mcp_servers.$name]" "$codex_config"
  done
  check_item mcp-codex slack test -d "$CODEX_SLACK_PLUGIN_DIR"
  check_item 1password signed-in op vault list --account "$OP_ACCOUNT"
  [ "$CHECK_MISSING" = false ]
}

# check_item <group> <item> <command...> — print "ok <group> <item>" when the command succeeds, else "missing <group> <item>".
check_item() {
  local group=$1 item=$2
  shift 2
  if "$@" > /dev/null 2>&1 < /dev/null; then
    echo "ok $group $item"
  else
    echo "missing $group $item"
    CHECK_MISSING=true
  fi
}

# package_present <package> — succeed when the tools of <package> are on this Mac.
package_present() {
  local entry
  if entry="$(brewfile_entry "$1")"; then
    is_already_installed "${entry#* }"
    return
  fi
  case $1 in
    zsh) is_already_installed zsh && is_already_installed zsh-syntax-highlighting && is_already_installed starship && is_already_installed zoxide ;;
    fzf) [ -f "$HOME/.fzf.zsh" ] ;;
    python) is_already_installed pyenv && is_already_installed pipx ;;
    node) is_already_installed nvm && [ -n "$(ls -A "$HOME/.nvm/versions/node" 2>/dev/null)" ] ;;
    gh) is_already_installed gh ;;
    rust) has_command rustup || [ -x "$HOME/.cargo/bin/rustup" ] || is_already_installed rustup ;;
    terraform) is_already_installed hashicorp/tap/terraform ;;
    gcloud) is_already_installed gcloud-cli ;;
    docker) is_already_installed orbstack ;;
    tmux) is_already_installed tmux && [ -d "$HOME/.tmux/plugins/tpm" ] ;;
    neovim) is_already_installed neovim ;;
    1password) is_already_installed 1password && is_already_installed 1password-cli ;;
    tailscale) is_already_installed tailscale-app ;;
    claude-code) has_command claude ;;
    claude-config)
      [ "$HOME/.claude/skills" -ef "$HOME/dotfile/.claude/skills" ] &&
        [ "$HOME/.claude/CLAUDE.md" -ef "$HOME/dotfile/CLAUDE_GLOBAL.md" ] &&
        [ "$HOME/.codex/AGENTS.md" -ef "$HOME/dotfile/AGENTS_GLOBAL.md" ]
      ;;
    # The Grok install script puts grok in ~/.grok/bin. Only .zshrc adds that folder to PATH.
    grok) has_command grok || [ -x "$HOME/.grok/bin/grok" ] ;;
    beluga) [ -d "$BELUGA_APP" ] ;;
    runcat) runcat_runner_installed ;;
    *) return 1 ;;
  esac
}

# has_command <name> — succeed when <name> is on PATH or in ~/.local/bin (the official install scripts put it there).
has_command() {
  command -v "$1" > /dev/null || [ -x "$HOME/.local/bin/$1" ]
}

# add_local_bin_to_path — put ~/.local/bin on PATH. The claude install script puts claude there.
add_local_bin_to_path() {
  case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
}

# Install prerequisites (always run)
install_prerequisites() {
  echo "=== Installing Prerequisites ==="

  # Check if brew is already installed
  if ! command -v brew &> /dev/null
  then
    echo "brew could not be found"
    echo "Installing brew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    # shellcheck disable=SC2016 # Write the command for the next shell.
    append_line 'eval "$(/opt/homebrew/bin/brew shellenv)"' "$HOME/.zprofile"
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    echo "brew is already installed"
    if [ "$INTERACTIVE_MODE" = true ]; then
      brew update && brew upgrade
    else
      brew_upgrade_plan
    fi
  fi

  # Install necessary dependencies
  echo "Installing dependencies..."
  if [ "$INTERACTIVE_MODE" = true ]; then
    brew install "${PREREQUISITE_FORMULAE[@]}"
  else
    # A package install does not upgrade formulae that are already installed.
    HOMEBREW_NO_INSTALL_UPGRADE=1 brew install "${PREREQUISITE_FORMULAE[@]}"
  fi
}

# Setup core configuration (always run)
setup_core() {
  echo "=== Setting up Core Configuration ==="

  # Cloning dotfile repo
  if [ -d "$HOME/dotfile" ]; then
    echo "dotfile repo already exists"
  else
    echo "Cloning dotfile repo..."
    git clone https://github.com/rstagi/dotfile.git "$HOME"/dotfile
  fi

  # Configuring git
  link_gitconfig() {
    replace_with_link "$HOME/dotfile/.gitconfig" "$HOME/.gitconfig"
  }

  if [ "$INTERACTIVE_MODE" = true ]; then
    read -r -p "Do you want to configure git with the proper dotfile? (y/n) " choice
    case "$choice" in
      y|Y|yes|YES ) link_gitconfig;;
      * ) echo "ok, skipping git configuration";;
    esac
  else
    echo "Configuring git automatically..."
    link_gitconfig
  fi
}

# install_all — the full interactive install: the Brewfile, then each configured package.
install_all() {
  local package
  if read_yes "Do you want to install the apps and CLI tools of the Brewfile?"; then
    brew bundle --file="$BREWFILE"
  fi
  for package in "${CONFIGURED_PACKAGES[@]}"; do
    install_configured "$package" || echo "Warning: the $package step failed" >&2
  done
}

# install_requested <package> — install <package> in package mode and add its result line to PACKAGE_RESULTS.
# A step that exits 0 but leaves the tool missing counts as failed.
install_requested() {
  local package=$1 rc
  PACKAGE_SKIP_REASON=""
  PACKAGE_FAIL_REASON=""
  install_package "$package"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    PACKAGE_RESULTS+=("failed $package: ${PACKAGE_FAIL_REASON:-the install step exited with $rc}")
  elif [ -n "$PACKAGE_SKIP_REASON" ]; then
    PACKAGE_RESULTS+=("skipped $package: $PACKAGE_SKIP_REASON")
  elif ! package_present "$package"; then
    PACKAGE_RESULTS+=("failed $package: ${PACKAGE_FAIL_REASON:-it is still missing after the install step}")
  else
    PACKAGE_RESULTS+=("ok $package")
  fi
}

# print_summary — print the result line of each requested package. Return 1 when a package failed.
print_summary() {
  local line status=0
  echo "=== Summary ==="
  for line in "${PACKAGE_RESULTS[@]}"; do
    echo "$line"
    case "$line" in failed\ *) status=1 ;; esac
  done
  [ "$status" -eq 0 ] && echo "Done!"
  return "$status"
}

# install_package <package> — install the dependencies of <package>, then <package>.
install_package() {
  local package=$1 entry
  echo "=== Installing $package ==="

  if ! resolve_dependencies "$package"; then
    PACKAGE_FAIL_REASON="a dependency failed: $(get_dependencies "$package")"
    return 1
  fi

  if entry="$(brewfile_entry "$package")"; then
    case "$entry" in
      cask\ *) install_pkg_if_needed "${entry#cask }" "--cask" ;;
      *) install_pkg_if_needed "${entry#brew }" ;;
    esac
  else
    install_configured "$package"
  fi
}

# Dependency mapping
get_dependencies() {
  case $1 in
    "claude-config") echo "claude-code" ;;
    *) echo "" ;;
  esac
}

# Dependency resolution
resolve_dependencies() {
  local dep
  for dep in $(get_dependencies "$1"); do
    install_package "$dep" || return 1
  done
}

# install_configured <package> — run the install step of a configured package. Install no dependency.
install_configured() {
  case $1 in
    "zsh") install_zsh ;;
    "fzf") install_fzf ;;
    "python") install_python ;;
    "node") install_node ;;
    "gh") install_gh ;;
    "rust") install_rust ;;
    "terraform") install_terraform ;;
    "gcloud") install_gcloud ;;
    "docker") install_docker ;;
    "tmux") install_tmux ;;
    "neovim") install_neovim ;;
    "1password") install_1password ;;
    "tailscale") install_tailscale ;;
    "claude-code") install_claude_code ;;
    "claude-config") install_claude_config ;;
    "grok") install_grok ;;
    "beluga") install_beluga ;;
    "runcat") install_runcat ;;
    *) echo "Unknown package: $1" ;;
  esac
}

# Utility functions
# is_already_installed <brew name> — "hashicorp/tap/terraform" counts as installed when brew lists "terraform".
is_already_installed() {
  brew_list | grep -Fx "${1##*/}" > /dev/null
}

# brew_list — print the installed formulae and casks. --check sets BREW_LIST_CACHE to read brew list one time.
brew_list() {
  if [ -n "${BREW_LIST_CACHE+set}" ]; then
    printf '%s\n' "$BREW_LIST_CACHE"
  else
    brew list 2>/dev/null
  fi
}

install_pkg() {
  brew update && brew install ${2:+"$2"} "$1"
}

install_pkg_if_needed() {
  if is_already_installed "$1"; then
    echo "$1 is already installed"
    return 0
  else
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "$1 is not installed. Do you want to install it?"; then
        install_pkg "$1" "${2:-}" || return 1
        return 0
      else
        return 1
      fi
    else
      echo "Installing $1..."
      if ! install_pkg "$1" "${2:-}"; then
        PACKAGE_FAIL_REASON="brew install $1 failed"
        return 1
      fi
      return 0
    fi
  fi
}

# want_install <name> — succeed in package mode. In interactive mode, ask the user.
want_install() {
  [ "$INTERACTIVE_MODE" = true ] || return 0
  read_yes "$1 is not installed. Do you want to install it?"
}

read_yes() {
  read -r -p "$1 (y/n) " choice
  case "$choice" in
    y|Y|yes|YES ) return 0;;
    * ) return 1;;
  esac
}

# link_file <source> <link> — make <link> a symbolic link to <source>.
# Skip the step when <link> already points to <source>. Keep a different file and print a warning.
link_file() {
  if [ "$2" -ef "$1" ]; then
    echo "$2 already links to $1"
  elif [ -e "$2" ] || [ -L "$2" ]; then
    echo "Warning: $2 exists and is not a link to $1. The installer keeps it." >&2
    echo "To use the dotfile version, run: ln -sfn $1 $2" >&2
  else
    ln -s "$1" "$2"
  fi
}

# replace_with_link <source> <link> — make <link> a symbolic link to <source>.
# Skip the step when <link> already points to <source>. Move a different file or folder to a new backup first.
replace_with_link() {
  if [ ! "$2" -ef "$1" ] && { [ -e "$2" ] || [ -L "$2" ]; }; then
    backup_file "$2" || return 1
  fi
  link_file "$1" "$2"
}

# backup_file <path> — move <path> to the new backup path <path>.bak.<timestamp>.
# Add a number when that backup path exists. Thus a backup never replaces an older backup or goes into a backup folder.
backup_file() {
  local base backup n=0
  base="$1.bak.$(date +%Y%m%d%H%M%S)"
  backup="$base"
  while [ -e "$backup" ] || [ -L "$backup" ]; do
    n=$((n + 1))
    backup="$base.$n"
  done
  mv "$1" "$backup" || return 1
  echo "Moved $1 to $backup"
}

# append_line <line> <file> — add <line> to the end of <file>. Skip the step when <file> already has that exact line.
append_line() {
  grep -qxF -- "$1" "$2" 2>/dev/null && return 0
  # Start the line on a new line when the last line of <file> has no newline.
  if [ -s "$2" ] && [ -n "$(tail -c 1 "$2")" ]; then
    echo >> "$2"
  fi
  printf '%s\n' "$1" >> "$2"
}

# Individual package installation functions
install_zsh() {
  if install_pkg_if_needed "zsh"; then
    brew update && brew install zsh
    # chsh asks for a password. Package mode never asks a question, so only the full interactive install runs it.
    if [ "$INTERACTIVE_MODE" = true ]; then
      chsh zsh
    fi

    # Install zsh-syntax-highlighting via brew
    install_pkg_if_needed "zsh-syntax-highlighting"

    # Install the starship prompt and zoxide. .zshrc uses both.
    install_pkg_if_needed "starship"
    install_pkg_if_needed "zoxide"

    # Link .zshrc
    link_zshrc() {
      replace_with_link "$HOME/dotfile/.zshrc" "$HOME/.zshrc"
    }

    if [ "$HOME/.zshrc" -ef "$HOME/dotfile/.zshrc" ]; then
      echo "$HOME/.zshrc already links to $HOME/dotfile/.zshrc"
    elif [ -f "$HOME/.zshrc" ]; then
      if [ "$INTERACTIVE_MODE" = true ]; then
        if read_yes ".zshrc already exists. Do you want to override it?"; then
          link_zshrc
        else
          echo "ok, skipping .zshrc override"
        fi
      else
        echo "Overriding .zshrc..."
        link_zshrc
      fi
    else
      link_zshrc
    fi
  fi
}

install_fzf() {
  if [ "$INTERACTIVE_MODE" = true ]; then
    if read_yes "Do you want to setup fzf?"; then
      "$(brew --prefix)/opt/fzf/install"
    fi
  else
    # The flags answer each question of the fzf install script. .zshrc sources ~/.fzf.zsh.
    echo "Configuring fzf..."
    "$(brew --prefix)/opt/fzf/install" --key-bindings --completion --no-update-rc --no-bash --no-fish
  fi
}

install_python() {
  if install_pkg_if_needed "pyenv"; then
    install_pkg_if_needed "pipx"
    configure_python() {
      brew update && brew upgrade pyenv
      append_line "source $HOME/dotfile/.zshrc_python_ext" "$HOME/.zshrc_ext"
      export PYENV_ROOT="$HOME/.pyenv"
      command -v pyenv >/dev/null || export PATH="$PYENV_ROOT/bin:$PATH"
      eval "$(pyenv init -)"
      CFLAGS="-I$(brew --prefix xz)/include -I$(brew --prefix openssl)/include" LDFLAGS="-L$(brew --prefix xz)/lib -L$(brew --prefix openssl)/lib" pyenv install -s 3
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to configure python?"; then
        configure_python
      fi
    else
      echo "Configuring python..."
      configure_python
    fi
  fi
}

install_node() {
  if install_pkg_if_needed "nvm"; then
    configure_node() {
      # nvm is a shell function from nvm.sh, not a command.
      export NVM_DIR="$HOME/.nvm"
      mkdir -p "$NVM_DIR"
      # shellcheck disable=SC1091 # nvm.sh comes from brew.
      [ -s "$(brew --prefix nvm)/nvm.sh" ] && . "$(brew --prefix nvm)/nvm.sh"
      nvm install node
      append_line "plugins+=(npm)" "$HOME/.zshrc_additional_plugins"
      append_line "plugins+=(node)" "$HOME/.zshrc_additional_plugins"
      append_line "source $HOME/dotfile/.zshrc_node_ext" "$HOME/.zshrc_ext"
      npm install --global yarn
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to install node?"; then
        configure_node
      fi
    else
      echo "Installing node..."
      configure_node
    fi
  fi
}

install_gh() {
  if install_pkg_if_needed "gh"; then
    configure_gh() {
      TARGET_PATH="$(brew --prefix)/share/zsh/site-functions"
      if [ ! -f "$TARGET_PATH/_gh" ]; then
        mkdir -p "$TARGET_PATH" && gh completion -s zsh > "$TARGET_PATH/_gh" && chmod +x "$TARGET_PATH/_gh"
      fi
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to configure gh?"; then
        configure_gh
      fi
    else
      echo "Configuring gh..."
      configure_gh
    fi
  fi
}

install_rust() {
  local rustup_path rustup_bin
  # An existing rustup counts as installed, also when it does not come from brew.
  if rustup_path="$(command -v rustup)"; then
    echo "rustup is already installed: $rustup_path"
    rustup_bin="$(dirname "$rustup_path")"
  else
    install_pkg_if_needed "rustup" || return 1
    rustup_bin="$(brew --prefix rustup)/bin"
  fi
  export PATH="$HOME/.cargo/bin:$rustup_bin:$PATH"
  "$rustup_bin/rustup" default stable
}

install_terraform() {
  # .zshrc_terraform_ext sets the completion. Thus the step does not run terraform -install-autocomplete.
  if install_pkg_if_needed "hashicorp/tap/terraform"; then
    append_line "source $HOME/dotfile/.zshrc_terraform_ext" "$HOME/.zshrc_ext"
  fi
}

install_gcloud() {
  if install_pkg_if_needed "gcloud-cli" "--cask"; then
    configure_gcloud() {
      append_line "plugins+=(gcloud)" "$HOME/.zshrc_additional_plugins"
      append_line "source $HOME/dotfile/.zshrc_gcloud_ext" "$HOME/.zshrc_ext"
      gcloud_installed=true
      if [ "$INTERACTIVE_MODE" = true ]; then
        gcloud auth login --update-adc --enable-gdrive-access
        gcloud auth application-default login
      elif [ -z "$(gcloud auth list --filter=status:ACTIVE --format='value(account)' 2>/dev/null)" ]; then
        # The sign-in opens a browser and waits. Package mode never waits for the user.
        PACKAGE_SKIP_REASON="sign in: gcloud auth login --update-adc --enable-gdrive-access && gcloud auth application-default login"
      fi
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to configure gcloud?"; then
        configure_gcloud
      fi
    else
      echo "Configuring gcloud..."
      configure_gcloud
    fi
  fi
}

# OrbStack supplies docker, docker compose, docker buildx and their completions.
install_docker() {
  if install_pkg_if_needed "orbstack" "--cask"; then
    configure_docker() {
      append_line "source $HOME/dotfile/.zshrc_docker_ext" "$HOME/.zshrc_ext"

      if [ "$gcloud_installed" = "true" ]; then
        gcloud auth configure-docker
      fi
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to configure docker?"; then
        configure_docker
      fi
    else
      echo "Configuring docker..."
      configure_docker
    fi
  fi
}

install_tmux() {
  if install_pkg_if_needed "tmux"; then
    configure_tmux() {
      if [ -d "$HOME/.tmux/plugins/tpm" ]; then
        echo "tpm is already installed"
      else
        git clone https://github.com/tmux-plugins/tpm "$HOME/.tmux/plugins/tpm" || return 1
      fi
      link_file "$HOME/dotfile/.tmux.conf" "$HOME/.tmux.conf"
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to configure tmux?"; then
        configure_tmux
      fi
    else
      echo "Configuring tmux..."
      configure_tmux
    fi
  fi
}

install_neovim() {
  if install_pkg_if_needed "neovim"; then
    configure_neovim() {
      append_line "source $HOME/dotfile/.zshrc_vim_ext" "$HOME/.zshrc_ext"

      # Setup LazyVim config by symlinking from dotfile repo
      mkdir -p "$HOME"/.config
      replace_with_link "$HOME/dotfile/nvim" "$HOME/.config/nvim" || return 1
      echo "LazyVim config linked. Plugins will install on first nvim launch."
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to configure neovim with LazyVim?"; then
        configure_neovim
      fi
    else
      echo "Configuring neovim with LazyVim..."
      configure_neovim
    fi
  fi
}

install_1password() {
  if install_pkg_if_needed "1password" "--cask"; then
    install_pkg_if_needed "1password-cli" "--cask"
  fi
}

install_tailscale() {
  if install_pkg_if_needed "tailscale-app" "--cask"; then
    configure_tailscale() {
      if tailscale status &>/dev/null; then
        # Disable MagicDNS to avoid iPhone hotspot DNS64 conflicts
        tailscale set --accept-dns=false
        echo "Tailscale configured: MagicDNS disabled"
      else
        echo "Tailscale installed but not logged in yet."
        echo "Run: open -a Tailscale && tailscale login"
        echo "Then: tailscale set --accept-dns=false"
        PACKAGE_SKIP_REASON="sign in: open -a Tailscale && tailscale login, then ./install.sh tailscale"
      fi
    }
    if [ "$INTERACTIVE_MODE" = true ]; then
      if read_yes "Do you want to configure Tailscale (disable MagicDNS for hotspot compatibility)?"; then
        configure_tailscale
      fi
    else
      echo "Configuring Tailscale..."
      configure_tailscale
    fi
  fi
}

install_claude_code() {
  if has_command claude; then
    echo "claude-code is already installed"
  elif want_install "claude-code"; then
    echo "Installing claude-code..."
    curl -fsSL https://claude.ai/install.sh | bash
  fi
  # claude-config runs claude.
  add_local_bin_to_path
}

install_claude_config() {
  configure_claude() {
    # Symlink entire agents and skills folders from dotfile
    mkdir -p ~/.claude
    replace_with_link "$HOME/dotfile/.claude/agents" "$HOME/.claude/agents" || return 1
    replace_with_link "$HOME/dotfile/.claude/skills" "$HOME/.claude/skills" || return 1
    append_line "source $HOME/dotfile/.zshrc_claude_ext" "$HOME/.zshrc_ext"

    # Symlink global instruction files from dotfile repo
    replace_with_link "$HOME/dotfile/CLAUDE_GLOBAL.md" "$HOME/.claude/CLAUDE.md" || return 1
    mkdir -p ~/.codex
    replace_with_link "$HOME/dotfile/AGENTS_GLOBAL.md" "$HOME/.codex/AGENTS.md" || return 1
    # Grok Build reads global rules from ~/.grok/AGENTS.md
    mkdir -p ~/.grok
    replace_with_link "$HOME/dotfile/AGENTS_GLOBAL.md" "$HOME/.grok/AGENTS.md" || return 1
    # Share the agent skills through current/legacy Codex discovery and Ratel Local.
    # Use the script next to this file, as for the Brewfile. A piped install uses the cloned repo.
    local skills_installer="$SCRIPT_DIR/install-agent-skills.sh"
    [ -x "$skills_installer" ] || skills_installer="$HOME/dotfile/install-agent-skills.sh"
    if ! "$skills_installer" --source ~/dotfile/.claude/skills; then
      echo "Failed to install shared agent skills" >&2
      return 1
    fi

    # Let Codex reuse repository-level CLAUDE.md files when AGENTS.md is absent
    local codex_config="$HOME/.codex/config.toml"
    touch "$codex_config"
    if ! grep -q "^project_doc_fallback_filenames" "$codex_config"; then
      local tmp_config
      tmp_config=$(mktemp)
      {
        echo 'project_doc_fallback_filenames = ["CLAUDE.md"]'
        echo
        cat "$codex_config"
      } > "$tmp_config"
      mv "$tmp_config" "$codex_config"
    fi

    configure_mcp_servers
    install_codex_slack_plugin

    # Built-in "You should know" observer plugin (off by default)
    grep -q '"cc-plugin-you-should-know@builtin": true' "$HOME/.claude/settings.json" 2>/dev/null || \
      claude plugin enable cc-plugin-you-should-know@builtin --scope user

    echo "Agent config installed (Claude Code, Codex, Grok, MCP servers)"
  }

  if [ "$INTERACTIVE_MODE" = true ]; then
    if read_yes "Do you want to configure Claude (agents, skills, MCP)?"; then
      configure_claude
    fi
  else
    echo "Configuring Claude..."
    configure_claude
  fi
}

# configure_mcp_servers — add each server of MCP_SERVERS to Claude Code and Codex.
# Skip a server that the agent already has. Skip a key server with no key and print a warning.
# Never print a key.
configure_mcp_servers() {
  local entry name transport target auth key_ref key_env key client_id callback_port need_claude need_codex
  local codex_config="$HOME/.codex/config.toml" oauth_servers=() keyless_servers=()
  mkdir -p "$HOME/.codex" && touch "$codex_config"
  for entry in "${MCP_SERVERS[@]}"; do
    IFS='|' read -r name transport target auth key_ref key_env <<< "$entry"
    [ "$auth" = oauth ] && oauth_servers+=("$name")
    client_id="" callback_port=""
    [ "$auth" = oauth ] && client_id="$key_ref" callback_port="$key_env"
    need_claude=false need_codex=false
    claude mcp get "$name" &> /dev/null || need_claude=true
    codex_supports_mcp "$entry" && ! grep -qxF "[mcp_servers.$name]" "$codex_config" && need_codex=true
    if [ "$need_claude" = false ] && [ "$need_codex" = false ]; then
      echo "MCP $name: already configured"
      continue
    fi
    key=""
    if [ "$auth" = key ]; then
      key="$(mcp_key "$key_ref" "$key_env")"
      if [ -z "$key" ]; then
        echo "Warning: MCP $name: no key (1Password '$key_ref'${key_env:+ or \$$key_env}). Skipped." >&2
        keyless_servers+=("$name")
        continue
      fi
    fi
    if [ "$need_claude" = true ]; then
      add_claude_mcp "$name" "$transport" "$target" "$key" "$client_id" "$callback_port" && echo "MCP $name: added to Claude Code"
    fi
    if [ "$need_codex" = true ]; then
      add_codex_mcp "$name" "$transport" "$target" "$key" "$codex_config" && echo "MCP $name: added to Codex"
    fi
    # Ratel Local gets only parallel-search.
    if [ "$name" = parallel-search ] && command -v ratel-local &> /dev/null && ! ratel-local mcp get "$name" &> /dev/null; then
      ratel-local mcp add --transport http --header "Authorization: Bearer $key" "$name" "$target" > /dev/null
    fi
  done
  echo "Sign in to the OAuth MCP servers on this Mac: ${oauth_servers[*]} (Claude Code: /mcp; Codex: codex mcp login <name>)"
  if [ "${#keyless_servers[@]}" -gt 0 ]; then
    PACKAGE_SKIP_REASON="no key for MCP ${keyless_servers[*]}: sign in to 1Password ($OP_ACCOUNT), then ./install.sh claude-config"
  fi
}

# install_codex_slack_plugin — give Codex Slack through the plugin of OpenAI. A failure prints a warning only.
install_codex_slack_plugin() {
  if [ -d "$CODEX_SLACK_PLUGIN_DIR" ]; then
    echo "Codex: the Slack plugin is already installed"
  elif codex plugin add "$CODEX_SLACK_PLUGIN" > /dev/null 2>&1 < /dev/null; then
    echo "Codex: added the Slack plugin"
  else
    echo "Warning: Codex: the Slack plugin is not installed. Sign in to Codex, then run: codex plugin add $CODEX_SLACK_PLUGIN" >&2
  fi
}

# codex_supports_mcp <MCP_SERVERS entry> — fail for an oauth server with a registered client: the client belongs to Claude Code.
codex_supports_mcp() {
  local auth client_id
  IFS='|' read -r _ _ _ auth client_id _ <<< "$1"
  [ "$auth" != oauth ] || [ -z "$client_id" ]
}

# mcp_key <1Password ref> <env var> — print the key from the env var, else from 1Password. Print nothing when both are empty.
mcp_key() {
  if [ -n "$2" ] && [ -n "${!2:-}" ]; then
    printf '%s' "${!2}"
  else
    # A Mac with more than one 1Password account needs --account.
    op read --account "$OP_ACCOUNT" "$1" 2>/dev/null
  fi
}

# add_claude_mcp <name> <http|stdio> <url or command> <key> <client id> <callback port> — add the server to Claude Code at user scope.
add_claude_mcp() {
  local command_words=()
  if [ "$2" = stdio ]; then
    read -r -a command_words <<< "$3"
    claude mcp add --scope user "$1" -- "${command_words[@]}" ${4:+"$4"} > /dev/null
  else
    claude mcp add --scope user --transport http ${5:+--client-id "$5" --callback-port "$6"} "$1" "$3" ${4:+--header "Authorization: Bearer $4"} > /dev/null
  fi
}

# add_codex_mcp <name> <http|stdio> <url or command> <key> <config> — append a [mcp_servers.<name>] table to <config>.
add_codex_mcp() {
  local command_words=() word args=""
  {
    printf '\n[mcp_servers.%s]\n' "$1"
    if [ "$2" = stdio ]; then
      read -r -a command_words <<< "$3"
      for word in "${command_words[@]:1}" ${4:+"$4"}; do
        args="${args:+$args, }\"$word\""
      done
      printf 'command = "%s"\nargs = [%s]\n' "${command_words[0]}" "$args"
    else
      printf 'url = "%s"\n' "$3"
      [ -z "$4" ] || printf 'http_headers = { Authorization = "Bearer %s" }\n' "$4"
    fi
  } >> "$5"
}

# Grok Build CLI. The Grok Bot app is a Brewfile entry (grok-bot).
install_grok() {
  if command -v grok &> /dev/null || [ -x "$HOME/.grok/bin/grok" ]; then
    echo "grok is already installed"
  elif want_install "grok"; then
    echo "Installing Grok Build..."
    curl -fsSL https://x.ai/cli/install.sh | bash
  fi
}

# Beluga has no cask. Install the aarch64 dmg of the latest GitHub release.
install_beluga() {
  local tmp rc
  if [ -d "$BELUGA_APP" ]; then
    echo "Beluga is already installed"
    return 0
  fi
  want_install "beluga" || return 0
  tmp="$(mktemp -d)" || return 1
  copy_beluga_from_latest_dmg "$tmp"
  rc=$?
  rm -rf "$tmp"
  return "$rc"
}

# copy_beluga_from_latest_dmg <tmp dir> — download the dmg to <tmp dir>, mount it and copy Beluga.app.
copy_beluga_from_latest_dmg() {
  local tmp="$1" url rc
  url="$(curl -fsSL "$BELUGA_RELEASE_API" | jq -r '.assets[]?.browser_download_url | select(endswith("_aarch64.dmg"))' | head -n 1)"
  if [ -z "$url" ]; then
    echo "beluga: the latest release has no aarch64 dmg" >&2
    return 1
  fi
  echo "Downloading $url..."
  curl -fsSL -o "$tmp/Beluga.dmg" "$url" || return 1
  mkdir -p "$tmp/mount" || return 1
  hdiutil attach -nobrowse -readonly -quiet -mountpoint "$tmp/mount" "$tmp/Beluga.dmg" || return 1
  ditto "$tmp/mount/Beluga.app" "$BELUGA_APP"
  rc=$?
  hdiutil detach -quiet "$tmp/mount" || hdiutil detach -quiet -force "$tmp/mount"
  [ "$rc" -eq 0 ] || return "$rc"
  # The app is not notarized. Without this step, Gatekeeper blocks the first open.
  xattr -dr com.apple.quarantine "$BELUGA_APP"
  echo "Beluga installed in $BELUGA_APP"
}

# install_runcat — add the ratel runner to RunCat Neo, else to RunCat, and select it. Skip when neither app is installed.
# macOS can block a write into the container of another app: then print the steps to add the runner by hand.
install_runcat() {
  local id
  if [ -d "$RUNCAT_NEO_APP" ]; then
    install_runcat_neo
    return
  fi
  if [ ! -d "$RUNCAT_APP" ]; then
    runcat_skip "install RunCat from the App Store"
    return 0
  fi
  id="$(jq -r .id "$RUNCAT_ASSETS/runner.json")" || return 1
  if runcat_runner_installed; then
    echo "RunCat: the ratel runner is already installed and selected"
    return 0
  fi
  want_install "the RunCat runner ratel" || return 0
  quit_runcat RunCat
  if ! copy_runcat_runner "$id"; then
    runcat_skip "macOS blocked the write. Add it by hand: RunCat > Self-made Runners, select the 6 frames in ~/dotfile/assets/runcat/ratel/"
    open -a RunCat
    return 0
  fi
  defaults write com.kyome.RunCat runnerId "$id"
  open -a RunCat
  echo "RunCat: added and selected the ratel runner"
}

# runcat_skip <reason> — print the skip line and keep the reason for the package summary.
runcat_skip() {
  echo "skipped runcat: $1"
  PACKAGE_SKIP_REASON="$1"
}

# runcat_runner_installed — succeed when the installed RunCat app (RunCat Neo first) has the ratel runner and selects it.
runcat_runner_installed() {
  if [ -d "$RUNCAT_NEO_APP" ]; then
    runcat_neo_runner_installed
    return
  fi
  runcat_classic_runner_installed
}

# runcat_classic_runner_installed — succeed when the RunCat container has the frames and the entry of the ratel runner,
# and RunCat selects it.
runcat_classic_runner_installed() {
  local id frame
  id="$(jq -r .id "$RUNCAT_ASSETS/runner.json" 2>/dev/null)" || return 1
  for frame in "$RUNCAT_ASSETS"/page-*.png; do
    cmp -s "$frame" "$RUNCAT_SUPPORT/$id/${frame##*/}" || return 1
  done
  jq -e --arg id "$id" 'any(.[]; .id == $id)' "$RUNCAT_SUPPORT/custom_runners.json" > /dev/null 2>&1 &&
    [ "$(defaults read com.kyome.RunCat runnerId 2>/dev/null)" = "$id" ]
}

# quit_runcat <app name> — quit the RunCat app, so it does not write its runner list over the change. Wait up to 5 s.
quit_runcat() {
  local n=0
  osascript -e "quit app \"$1\"" > /dev/null 2>&1
  while pgrep -x "$1" > /dev/null && [ "$n" -lt 10 ]; do
    sleep 0.5
    n=$((n + 1))
  done
}

# copy_runcat_runner <id> — copy the frames to the container and add the runner entry to custom_runners.json.
# Add the entry only when its id is missing. Keep the other runners. Fail when a write fails.
copy_runcat_runner() {
  local id=$1 list="$RUNCAT_SUPPORT/custom_runners.json" merged
  mkdir -p "$RUNCAT_SUPPORT/$id" 2>/dev/null || return 1
  cp "$RUNCAT_ASSETS"/page-*.png "$RUNCAT_SUPPORT/$id/" 2>/dev/null || return 1
  [ -f "$list" ] || printf '[]\n' > "$list" 2>/dev/null || return 1
  merged="$(jq -c --slurpfile entry "$RUNCAT_ASSETS/runner.json" \
    'if any(.[]; .id == $entry[0].id) then . else . + $entry end' "$list")" || return 1
  # Write in place (no mv): the file keeps its owner and its attributes in the container.
  printf '%s\n' "$merged" > "$list" 2>/dev/null
}

# install_runcat_neo — add the ratel runner to RunCat Neo and select it.
# Keep the id of a ratel runner that the user made by hand.
install_runcat_neo() {
  local id
  if runcat_neo_runner_installed; then
    echo "RunCat Neo: the ratel runner is already installed and selected"
    return 0
  fi
  want_install "the RunCat Neo runner ratel" || return 0
  id="$(runcat_neo_runner_id)" || return 1
  quit_runcat RunCatNeo
  if ! copy_runcat_neo_runner "$id"; then
    runcat_skip "macOS blocked the write. Add it by hand: RunCat Neo > Settings > Custom Runners, select the 6 frames in ~/dotfile/assets/runcat/ratel/"
    open -a RunCatNeo
    return 0
  fi
  defaults write com.kyome.Neo.RunCat RUNNER_ID "$id"
  open -a RunCatNeo
  echo "RunCat Neo: added and selected the ratel runner"
}

# runcat_neo_runner_installed — succeed when CUSTOM_RUNNERS.json has a ratel entry, its folder has each frame,
# and RunCat Neo selects it. RunCat Neo encodes the frames again, so the step does not compare their bytes.
runcat_neo_runner_installed() {
  local id i
  id="$(runcat_neo_existing_id)"
  [ -n "$id" ] || return 1
  for i in $(jq -r '.order[]' "$RUNCAT_ASSETS/runner.json" 2>/dev/null); do
    [ -f "$RUNCAT_NEO_SUPPORT/$id/frame-$i.png" ] || return 1
  done
  [ "$(defaults read com.kyome.Neo.RunCat RUNNER_ID 2>/dev/null)" = "$id" ]
}

# runcat_neo_runner_id — print the id of the ratel entry in CUSTOM_RUNNERS.json.
# Without an entry, print the id of runner.json without its ".com.self" suffix.
runcat_neo_runner_id() {
  local id
  id="$(runcat_neo_existing_id)"
  [ -n "$id" ] || id="$(jq -r '.id | sub("\\.com\\.self$"; "")' "$RUNCAT_ASSETS/runner.json")" || return 1
  printf '%s\n' "$id"
}

# runcat_neo_existing_id — print the id of the first entry named ratel in CUSTOM_RUNNERS.json. Print nothing when there is none.
runcat_neo_existing_id() {
  jq -r 'first(.[] | select(.name == "ratel") | .id) // empty' "$RUNCAT_NEO_SUPPORT/CUSTOM_RUNNERS.json" 2>/dev/null
}

# copy_runcat_neo_runner <id> — copy page-N.png to <id>/frame-N.png and add the runner entry to CUSTOM_RUNNERS.json.
# Add the entry only when its id is missing. Keep the other runners. Fail when a write fails.
copy_runcat_neo_runner() {
  local id=$1 list="$RUNCAT_NEO_SUPPORT/CUSTOM_RUNNERS.json" frame n merged
  mkdir -p "$RUNCAT_NEO_SUPPORT/$id" 2>/dev/null || return 1
  for frame in "$RUNCAT_ASSETS"/page-*.png; do
    n="${frame##*/page-}"
    cp "$frame" "$RUNCAT_NEO_SUPPORT/$id/frame-$n" 2>/dev/null || return 1
  done
  [ -f "$list" ] || printf '[]\n' > "$list" 2>/dev/null || return 1
  merged="$(jq -c --arg id "$id" --slurpfile runner "$RUNCAT_ASSETS/runner.json" \
    'if any(.[]; .id == $id) then . else . + [{frameOrder: $runner[0].order, id: $id, isTemplate: $runner[0].template, name: $runner[0].name}] end' \
    "$list")" || return 1
  # Write in place (no mv): the file keeps its owner and its attributes in the container.
  printf '%s\n' "$merged" > "$list" 2>/dev/null
}

# Run main function with all arguments
main "$@"
