#!/usr/bin/env bash
# ==============================================================================
# git-sync.sh - Keep your branch up to date with the base branch
# ==============================================================================
# Fetches latest changes and rebases your current branch on top of the
# base branch, handling stashing of uncommitted work automatically.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Sync your current branch with the latest base branch changes.

Options:
  --base BRANCH   Base branch to sync from (default: auto-detect)
  --merge         Use merge instead of rebase
  --dry-run       Show what would be done without making changes
  --verbose       Show detailed output
  --help, -h      Show this help message

What it does:
  1. Stashes any uncommitted changes
  2. Fetches latest from remote
  3. Rebases (or merges) base branch into your current branch
  4. Restores stashed changes
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# Parse script-specific arguments
SYNC_BASE=""
USE_MERGE=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --base)  SYNC_BASE="$2"; shift 2 ;;
        --merge) USE_MERGE=true; shift ;;
        *)       die "Unexpected argument: $1" ;;
    esac
done

require_git_repo

CURRENT="$(current_branch)"
if [[ -z "$CURRENT" ]]; then
    die "Cannot determine current branch. Are you in a detached HEAD state?"
fi

if [[ -z "$SYNC_BASE" ]]; then
    SYNC_BASE="$(get_base_branch)"
fi

header "Sync Branch"

echo -e "Current branch: ${BOLD}${CURRENT}${NC}"
echo -e "Syncing with:   ${BOLD}${SYNC_BASE}${NC}"
echo -e "Strategy:       ${BOLD}$(if $USE_MERGE; then echo "merge"; else echo "rebase"; fi)${NC}"
echo ""

# Warn if on the base branch itself
if [[ "$CURRENT" == "$SYNC_BASE" ]]; then
    warn "You are on the base branch (${SYNC_BASE}). Just pulling latest."
    fetch_latest
    run git pull origin "$SYNC_BASE"
    success "Branch '${SYNC_BASE}' is up to date."
    exit 0
fi

# Stash uncommitted changes
stashed=false
if auto_stash; then
    stashed=true
fi

# Fetch latest
fetch_latest

# Update the base branch reference
info "Updating ${SYNC_BASE}..."
run git fetch origin "${SYNC_BASE}:${SYNC_BASE}" 2>/dev/null || {
    # If the above fails (e.g., base branch is checked out), fetch and use FETCH_HEAD
    run git fetch origin "$SYNC_BASE"
}

# Rebase or merge
if $USE_MERGE; then
    info "Merging ${SYNC_BASE} into ${CURRENT}..."
    if ! run git merge "origin/${SYNC_BASE}"; then
        echo ""
        error "Merge conflicts detected!"
        echo ""
        echo -e "To resolve conflicts:"
        echo -e "  ${CYAN}1.${NC} Fix the conflicted files"
        echo -e "  ${CYAN}2.${NC} Run: ${BOLD}git add <resolved-files>${NC}"
        echo -e "  ${CYAN}3.${NC} Run: ${BOLD}git merge --continue${NC}"
        echo ""
        echo -e "To abort: ${BOLD}git merge --abort${NC}"
        exit 1
    fi
else
    info "Rebasing ${CURRENT} onto ${SYNC_BASE}..."
    if ! run git rebase "origin/${SYNC_BASE}"; then
        echo ""
        error "Rebase conflicts detected!"
        echo ""
        echo -e "To resolve conflicts:"
        echo -e "  ${CYAN}1.${NC} Fix the conflicted files"
        echo -e "  ${CYAN}2.${NC} Run: ${BOLD}git add <resolved-files>${NC}"
        echo -e "  ${CYAN}3.${NC} Run: ${BOLD}git rebase --continue${NC}"
        echo ""
        echo -e "To abort: ${BOLD}git rebase --abort${NC}"
        echo ""
        if $stashed; then
            warn "You have stashed changes. After resolving, run: git stash pop"
        fi
        exit 1
    fi
fi

# Restore stashed changes
if $stashed; then
    auto_stash_pop
fi

echo ""
success "Branch '${CURRENT}' is synced with '${SYNC_BASE}'!"

# Show ahead/behind status
AHEAD=$(git rev-list --count "origin/${SYNC_BASE}..HEAD" 2>/dev/null || echo "?")
echo -e "  Commits ahead of ${SYNC_BASE}: ${BOLD}${AHEAD}${NC}"
echo ""
