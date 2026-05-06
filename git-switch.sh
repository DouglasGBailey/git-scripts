#!/usr/bin/env bash
# ==============================================================================
# git-switch.sh - Switch between existing branches safely
# ==============================================================================
# Switches to an existing local branch with automatic stashing of uncommitted
# work. Supports interactive branch selection and optional post-switch sync.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] [BRANCH_NAME]

Switch to an existing local branch, safely stashing uncommitted work.

Arguments:
  BRANCH_NAME   Branch to switch to (e.g., feature/mybranch2)
                If omitted, interactive mode will list your branches.

Options:
  --sync        Sync the target branch with base branch after switching
  --dry-run     Show what would be done without making changes
  --verbose     Show detailed output
  --help, -h    Show this help message

What it does:
  1. Stashes any uncommitted changes on the current branch
  2. Switches to the target branch
  3. Restores any previously stashed changes for that branch
  4. Optionally syncs with the base branch (--sync)

Examples:
  $(basename "$0") feature/mybranch2
  $(basename "$0") --sync feature/mybranch2
  $(basename "$0")   # interactive mode — pick from a list
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
TARGET_BRANCH=""
DO_SYNC=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --sync) DO_SYNC=true; shift ;;
        *)
            if [[ -z "$TARGET_BRANCH" ]]; then
                TARGET_BRANCH="$1"
            else
                die "Unexpected argument: $1"
            fi
            shift
            ;;
    esac
done

require_git_repo

CURRENT="$(current_branch)"
if [[ -z "$CURRENT" ]]; then
    die "Cannot determine current branch. Are you in a detached HEAD state?"
fi

header "Switch Branch"

# --------------------------------------------------------------------------
# Determine target branch (argument or interactive selection)
# --------------------------------------------------------------------------
if [[ -z "$TARGET_BRANCH" ]]; then
    # Build list of local branches excluding the current one
    mapfile -t branches < <(git branch --format='%(refname:short)' | grep -v "^${CURRENT}$")

    if [[ ${#branches[@]} -eq 0 ]]; then
        die "No other local branches to switch to.\n  Create one with: ${BOLD}git start <branch-name>${NC}"
    fi

    echo -e "Current branch: ${BOLD}${GREEN}${CURRENT}${NC}"
    echo ""
    TARGET_BRANCH="$(select_option "Select branch to switch to:" "${branches[@]}")"
fi

# --------------------------------------------------------------------------
# Validate target branch
# --------------------------------------------------------------------------
if [[ "$TARGET_BRANCH" == "$CURRENT" ]]; then
    info "Already on branch '${TARGET_BRANCH}'. Nothing to do."
    exit 0
fi

if ! branch_exists_local "$TARGET_BRANCH"; then
    die "Branch '${TARGET_BRANCH}' does not exist locally.\n  To create it, run: ${BOLD}git start ${TARGET_BRANCH}${NC}"
fi

echo -e "Current branch: ${BOLD}${CURRENT}${NC}"
echo -e "Switch to:      ${BOLD}${GREEN}${TARGET_BRANCH}${NC}"
echo ""

# --------------------------------------------------------------------------
# Stash, switch, restore
# --------------------------------------------------------------------------
stashed=false
if auto_stash; then
    stashed=true
fi

run git checkout "$TARGET_BRANCH"

# Restore any stashed changes for this branch
if $stashed; then
    auto_stash_pop
fi

# --------------------------------------------------------------------------
# Optional sync
# --------------------------------------------------------------------------
if $DO_SYNC; then
    echo ""
    BASE="$(get_base_branch)"
    info "Syncing '${TARGET_BRANCH}' with '${BASE}'..."
    fetch_latest
    run git fetch origin "${BASE}:${BASE}" 2>/dev/null || run git fetch origin "$BASE"
    if ! run git rebase "origin/${BASE}"; then
        echo ""
        error "Rebase conflicts detected!"
        echo ""
        echo -e "To resolve conflicts:"
        echo -e "  ${CYAN}1.${NC} Fix the conflicted files"
        echo -e "  ${CYAN}2.${NC} Run: ${BOLD}git add <resolved-files>${NC}"
        echo -e "  ${CYAN}3.${NC} Run: ${BOLD}git rebase --continue${NC}"
        echo ""
        echo -e "To abort: ${BOLD}git rebase --abort${NC}"
        exit 1
    fi
    success "Branch synced with '${BASE}'"
fi

# --------------------------------------------------------------------------
# Show post-switch status
# --------------------------------------------------------------------------
echo ""
success "Switched to '${TARGET_BRANCH}'"
echo ""

# Ahead/behind info
BASE="$(get_base_branch)"
TRACKING=$(git rev-parse --abbrev-ref --symbolic-full-name "@{u}" 2>/dev/null || echo "none")
if [[ "$TRACKING" != "none" ]]; then
    AHEAD=$(git rev-list --count "${TRACKING}..HEAD" 2>/dev/null || echo "0")
    BEHIND=$(git rev-list --count "HEAD..${TRACKING}" 2>/dev/null || echo "0")
    echo -e "  Ahead:  ${GREEN}${AHEAD}${NC}  Behind: ${YELLOW}${BEHIND}${NC}  (vs remote)"
fi

# Commit count ahead of base
COMMIT_COUNT=$(git rev-list --count "${BASE}..HEAD" 2>/dev/null || echo "0")
echo -e "  Commits ahead of ${BASE}: ${BOLD}${COMMIT_COUNT}${NC}"

# Working tree
MODIFIED=$(git diff --name-only 2>/dev/null | wc -l | tr -d ' ')
UNTRACKED=$(git ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')
if [[ $MODIFIED -gt 0 || $UNTRACKED -gt 0 ]]; then
    echo -e "  Working tree: ${YELLOW}${MODIFIED} modified${NC}, ${CYAN}${UNTRACKED} untracked${NC}"
else
    echo -e "  Working tree: ${GREEN}clean${NC}"
fi
echo ""
