#!/bin/bash
# ==============================================================================
# git-create-repo.sh - Create a new GitHub repository and push current code
# ==============================================================================

# Source common utilities
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/lib/common.sh" ]]; then
    source "$SCRIPT_DIR/lib/common.sh"
else
    # Fallback if lib/common.sh is missing
    info() { echo -e "[INFO] $*"; }
    success() { echo -e "[OK] $*"; }
    warn() { echo -e "[WARN] $*" >&2; }
    error() { echo -e "[ERROR] $*" >&2; }
    die() { error "$@"; exit 1; }
    header() { echo -e "\n=== $* ==="; }
    confirm() { read -p "$1 [y/N]: " ans; [[ "$ans" =~ ^[yY] ]]; }
    select_option() {
        local prompt="$1"; shift; local options=("$@"); local i=1
        echo -e "$prompt"
        for opt in "${options[@]}"; do echo "  $i) $opt"; ((i++)); done
        local choice; read -p "Select [1-${#options[@]}]: " choice
        echo "${options[$((choice-1))]}"
    }
    run() { echo "Running: $*"; "$@"; }
    parse_common_flags() { REMAINING_ARGS=("$@"); }
fi

show_help() {
    cat << EOF
Usage: $(basename "$0") [REPO_NAME] [OWNER] [FLAGS]

Arguments:
  REPO_NAME    Name of the repository (default: current directory name)
  OWNER        GitHub user or organization (default: interactive choice)

Flags:
  --dry-run    Show what would be done without executing
  --verbose    Show detailed output
  --help       Show this help message
EOF
}

# Parse common flags
parse_common_flags "$@"
[[ "${REMAINING_ARGS[*]}" == *"--help"* ]] && show_help && exit 0
set -- "${REMAINING_ARGS[@]}"

# Get the repo name from the first argument, or default to the current directory name
REPO_NAME=${1:-$(basename "$PWD")}
REPO_OWNER=$2

# If owner not provided, let the user choose
if [[ -z "$REPO_OWNER" ]]; then
    info "Fetching available GitHub accounts..."
    CURRENT_USER=$(gh api user --jq .login 2>/dev/null || echo "")
    if [[ -z "$CURRENT_USER" ]]; then
        die "Not logged into GitHub CLI. Please run 'gh auth login' first."
    fi
    
    ORGS=$(gh api user/orgs --jq '.[].login' 2>/dev/null)
    
    OPTIONS=("$CURRENT_USER")
    while read -r org; do
        [[ -n "$org" ]] && OPTIONS+=("$org")
    done <<< "$ORGS"
    OPTIONS+=("Enter manually...")

    header "Repository Setup"
    echo "Repository name: $REPO_NAME"
    
    if [[ ${#OPTIONS[@]} -gt 2 ]]; then
        REPO_OWNER=$(select_option "Select the owner for '$REPO_NAME':" "${OPTIONS[@]}")
    else
        # Only one option (user), but we'll ask if they want to use it or enter manually
        if confirm "Create repository under '$CURRENT_USER'?"; then
            REPO_OWNER="$CURRENT_USER"
        else
            REPO_OWNER="Enter manually..."
        fi
    fi

    if [[ "$REPO_OWNER" == "Enter manually..." ]]; then
        read -rp "Enter GitHub username or organization: " REPO_OWNER
    fi
fi

[[ -z "$REPO_OWNER" ]] && die "Repository owner is required."

TARGET_REPO="$REPO_OWNER/$REPO_NAME"

# Ensure we have a README
if [[ ! -f README.md ]]; then
    info "Creating initial README.md..."
    echo "# $REPO_NAME" > README.md
fi

header "Initializing Local Repository"
run git init
run git add .
run git commit -m "Initial commit"

header "Creating Remote Repository"
info "Creating private repository on GitHub: $TARGET_REPO"

# Creates a private repo by default.
run gh repo create "$TARGET_REPO" --private --source=. --remote=origin --push

success "Your code is now on GitHub as '$TARGET_REPO'."
