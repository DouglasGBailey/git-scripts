#!/usr/bin/env bash
# ==============================================================================
# git-1.sh - Automated branch creation, commit, and PR
# ==============================================================================
# Combines git-start, git-save, and git-push-pr into a single command.
# Creates a branch, commits changes, pushes, and creates a PR automatically.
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
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] <branch-name>

Automated workflow: create branch, commit, push, and create PR.
Waits for PR to be merged, then runs cleanup automatically.

Arguments:
  BRANCH_NAME   Full branch name (e.g., feature/add-login-page)
                Spaces will be converted to dashes automatically.

Options:
  --base BRANCH     Base branch to create from (default: auto-detect)
  --open            Open PR URL in browser after creation
  --dry-run         Show what would be done without making changes
  --verbose         Show detailed output
  --help, -h        Show this help message

What it does:
  1. Creates a new branch from the base branch
  2. Commits all changes with message from branch name
  3. Pushes to remote and creates a PR
  4. Waits for merge (checks every 5 seconds, max 20 attempts)
  5. Runs cleanup automatically after merge

Examples:
  $(basename "$0") feature/add-login-page
  $(basename "$0") "bugfix/fix login issue"
  $(basename "$0") feature/PROJ-123-add-auth --open
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
BRANCH_NAME=""
BASE_BRANCH=""
OPEN_AFTER=true

while [[ $# -gt 0 ]]; do
    case "$1" in
        --base)  BASE_BRANCH="$2"; shift 2 ;;
        --open)  OPEN_AFTER=true; shift ;;
        -*)      die "Unexpected option: $1" ;;
        *)
            if [[ -z "$BRANCH_NAME" ]]; then
                BRANCH_NAME="$1"
            else
                die "Unexpected argument: $1"
            fi
            shift
            ;;
    esac
done

require_git_repo

header "Automated Workflow (git-full)"

# --------------------------------------------------------------------------
# Validate arguments
# --------------------------------------------------------------------------
if [[ -z "$BRANCH_NAME" ]]; then
    die "Branch name is required.\nUsage: $(basename "$0") <branch-name> [OPTIONS]"
fi

# --------------------------------------------------------------------------
# Step 1: Create branch
# --------------------------------------------------------------------------
echo ""
info "Step 1: Creating branch..."
echo ""

START_ARGS=("$BRANCH_NAME")
if [[ -n "$BASE_BRANCH" ]]; then
    START_ARGS+=(--from "$BASE_BRANCH")
fi

if ! "${SCRIPT_DIR}/git-start.sh" "${START_ARGS[@]}"; then
    die "Failed to create branch."
fi

# --------------------------------------------------------------------------
# Step 2: Commit changes
# --------------------------------------------------------------------------
echo ""
info "Step 2: Committing changes..."
echo ""

# Generate commit message from branch name
# Extract type and description from branch name
BRANCH_TYPE="${BRANCH_NAME%%/*}"
BRANCH_DESC="${BRANCH_NAME#*/}"

# Map branch type to commit type
COMMIT_TYPE="$BRANCH_TYPE"
case "$BRANCH_TYPE" in
    feature)  COMMIT_TYPE="feat" ;;
    bugfix)   COMMIT_TYPE="fix" ;;
    hotfix)   COMMIT_TYPE="fix" ;;
    docs)     COMMIT_TYPE="docs" ;;
    refactor) COMMIT_TYPE="refactor" ;;
    test)     COMMIT_TYPE="test" ;;
    chore)    COMMIT_TYPE="chore" ;;
esac

# Convert dashes to spaces and capitalize first letter
BRANCH_DESC="$(echo "$BRANCH_DESC" | tr '-' ' ')"
FIRST_CHAR="${BRANCH_DESC:0:1}"
REST="${BRANCH_DESC:1}"
BRANCH_DESC="$(echo "$FIRST_CHAR" | tr '[:lower:]' '[:upper:]')${REST}"

COMMIT_MESSAGE="${COMMIT_TYPE}: ${BRANCH_DESC}"

# Stage all changes and commit with message from branch name
if ! "${SCRIPT_DIR}/git-save.sh" -a -m "$COMMIT_MESSAGE"; then
    die "Failed to commit changes."
fi

# --------------------------------------------------------------------------
# Step 3: Push and create PR
# --------------------------------------------------------------------------
echo ""
info "Step 3: Pushing and creating PR..."
echo ""

# Generate PR title from branch name (same as commit description)
PR_TITLE="$BRANCH_DESC"

# Always use --wait to wait for merge and auto-cleanup
PUSH_PR_ARGS=(--title "$PR_TITLE" --wait)
if $OPEN_AFTER; then
    PUSH_PR_ARGS+=(--open)
fi

if ! "${SCRIPT_DIR}/git-push-pr.sh" "${PUSH_PR_ARGS[@]}"; then
    die "Failed to push and create PR."
fi

echo ""
success "Automated workflow complete!"
echo ""
