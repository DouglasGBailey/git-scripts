#!/usr/bin/env bash
# ==============================================================================
# git-full-create-repo.sh - Create a new GitHub repo and push all files
# ==============================================================================
# Single-step workflow: init, add all, commit, create remote repo, and push.
# Usage: git-full-create-repo.sh <repo-name>
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Resolve symlink to find actual script location
if [[ -L "${BASH_SOURCE[0]}" ]]; then
    REAL_PATH="$(readlink "${BASH_SOURCE[0]}")"
    if [[ "$REAL_PATH" != /* ]]; then
        REAL_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && cd "$(dirname "$REAL_PATH")" && pwd)"
    else
        REAL_PATH="$(dirname "$REAL_PATH")"
    fi
    SCRIPT_DIR="$REAL_PATH"
fi

source "${SCRIPT_DIR}/lib/common.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] <repo-name>

Create a new GitHub repository, add all files, commit, and push in one step.

Arguments:
  REPO_NAME   Name for the new GitHub repository

Options:
  --public          Create a public repository (default: private)
  --dry-run         Show what would be done without making changes
  --verbose         Show detailed output
  --help, -h        Show this help message

What it does:
  1. Initializes a local git repository (if not already one)
  2. Adds all files (git add -A)
  3. Commits with message "Initial commit"
  4. Creates the GitHub repository under your account
  5. Pushes to remote origin

Examples:
  $(basename "$0") my-new-project
  $(basename "$0") my-new-project --public
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+${REMAINING_ARGS[@]}}"

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
REPO_NAME=""
VISIBILITY="--private"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --public)   VISIBILITY="--public"; shift ;;
        -*)         die "Unexpected option: $1" ;;
        *)
            if [[ -z "$REPO_NAME" ]]; then
                REPO_NAME="$1"
            else
                die "Unexpected argument: $1"
            fi
            shift
            ;;
    esac
done

# --------------------------------------------------------------------------
# Validate
# --------------------------------------------------------------------------
if [[ -z "$REPO_NAME" ]]; then
    die "Repository name is required.\nUsage: $(basename "$0") <repo-name>"
fi

# Check gh CLI is available and authenticated
if ! command -v gh &>/dev/null; then
    die "GitHub CLI (gh) is not installed. Please install it first."
fi

CURRENT_USER="$(gh api user --jq .login 2>/dev/null)" || die "Not logged into GitHub CLI. Please run 'gh auth login' first."

header "Create Repository: ${CURRENT_USER}/${REPO_NAME}"

# --------------------------------------------------------------------------
# Step 1: Initialize local repo if needed
# --------------------------------------------------------------------------
if ! git rev-parse --is-inside-work-tree &>/dev/null; then
    info "Initializing local git repository..."
    run git init
fi

# --------------------------------------------------------------------------
# Step 2: Add all files
# --------------------------------------------------------------------------
info "Staging all files..."
run git add -A

# Check if there is anything to commit
if git diff --cached --quiet; then
    warn "Nothing to commit. Working tree is empty or already committed."
else
    # --------------------------------------------------------------------------
    # Step 3: Initial commit
    # --------------------------------------------------------------------------
    info "Creating initial commit..."
    run git commit -m "Initial commit"
fi

# --------------------------------------------------------------------------
# Step 4: Create GitHub repo and push
# --------------------------------------------------------------------------
info "Creating GitHub repository: ${CURRENT_USER}/${REPO_NAME}..."
run gh repo create "${CURRENT_USER}/${REPO_NAME}" \
    "$VISIBILITY" \
    --source=. \
    --remote=origin \
    --push

echo ""
success "Repository created and pushed: https://github.com/${CURRENT_USER}/${REPO_NAME}"
echo ""
