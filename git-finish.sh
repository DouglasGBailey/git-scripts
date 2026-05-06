#!/usr/bin/env bash
# ==============================================================================
# git-finish.sh - Sync branch and clean up after merge
# ==============================================================================
# Combines git-sync and git-cleanup: syncs your branch with base, then cleans
# up merged branches.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Sync your branch with the base branch and clean up merged branches.

Options:
  --base BRANCH   Base branch to sync from (default: auto-detect)
  --merge         Use merge instead of rebase for syncing
  --branch NAME   Specific branch to delete (default: current branch)
  --all           Delete ALL merged branches after syncing
  --prune-only    Only prune stale remote-tracking branches
  --dry-run       Show what would be done without making changes
  --verbose       Show detailed output
  --help, -h      Show this help message

What it does:
  1. Stashes any uncommitted changes
  2. Fetches latest from remote
  3. Rebases (or merges) base branch into your current branch
  4. Restores stashed changes
  5. Switches to the base branch
  6. Deletes merged local branches
  7. Deletes merged remote branches
  8. Prunes stale remote-tracking branches
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
SYNC_BASE=""
USE_MERGE=false
TARGET_BRANCH=""
CLEAN_ALL=false
PRUNE_ONLY=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --base)      SYNC_BASE="$2"; shift 2 ;;
        --merge)     USE_MERGE=true; shift ;;
        --branch)    TARGET_BRANCH="$2"; shift 2 ;;
        --all)       CLEAN_ALL=true; shift ;;
        --prune-only) PRUNE_ONLY=true; shift ;;
        *)           die "Unexpected argument: $1" ;;
    esac
done

require_git_repo

BASE="$(get_base_branch)"
CURRENT="$(current_branch)"

if [[ -z "$SYNC_BASE" ]]; then
    SYNC_BASE="$BASE"
fi

if [[ -z "$TARGET_BRANCH" ]]; then
    TARGET_BRANCH="$CURRENT"
fi

header "Finish Branch"

echo -e "Current branch: ${BOLD}${CURRENT}${NC}"
echo -e "Syncing with:   ${BOLD}${SYNC_BASE}${NC}"
echo -e "Strategy:       ${BOLD}$(if $USE_MERGE; then echo "merge"; else echo "rebase"; fi)${NC}"
echo ""

# --------------------------------------------------------------------------
# Prune-only mode
# --------------------------------------------------------------------------
if $PRUNE_ONLY; then
    info "Pruning stale remote-tracking branches..."
    run git fetch --prune
    success "Remote-tracking branches pruned"
    exit 0
fi

# --------------------------------------------------------------------------
# Sync phase - rebase or merge
# --------------------------------------------------------------------------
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

# --------------------------------------------------------------------------
# Cleanup phase - delete merged branches
# --------------------------------------------------------------------------
info "Switching to base branch '${SYNC_BASE}'..."
run git checkout "$SYNC_BASE"

# Pull latest on base branch
run git pull origin "$SYNC_BASE"

if $CLEAN_ALL; then
    # Clean all merged branches
    info "Finding all merged branches..."
    
    MERGED_BRANCHES=$(git branch --merged "$SYNC_BASE" | grep -v "^\*" | grep -v "$SYNC_BASE" | sed 's/^[[:space:]]*//' || true)
    
    if [[ -z "$MERGED_BRANCHES" ]]; then
        info "No merged branches to clean up."
        run git fetch --prune
        success "Finish complete!"
        exit 0
    fi
    
    echo -e "Merged branches to delete:"
    echo "$MERGED_BRANCHES" | while read -r branch; do
        echo -e "  ${RED}- ${branch}${NC}"
    done
    echo ""
    
    info "Deleting merged branches..."
    
    echo "$MERGED_BRANCHES" | while read -r branch; do
        if [[ -n "$branch" ]]; then
            run git branch -d "$branch"
            success "Deleted: ${branch}"
            
            # Delete remote branch if it exists
            if branch_exists_remote "$branch"; then
                run git push origin --delete "$branch"
                success "Remote branch deleted: ${branch}"
            fi
        fi
    done
    
    run git fetch --prune
    echo ""
    success "All merged branches cleaned up!"
else
    # Clean specific branch (the one we just finished)
    if [[ "$TARGET_BRANCH" != "$SYNC_BASE" ]]; then
        # Check if branch has been merged
        is_merged=false
        if git branch --merged "$SYNC_BASE" 2>/dev/null | grep -q "$TARGET_BRANCH"; then
            is_merged=true
        fi
        
        # Check for squash merge via GitHub CLI
        if ! $is_merged && command -v gh &>/dev/null; then
            pr_state=$(gh pr list --head "$TARGET_BRANCH" --state merged --json number -q '.[0].number' 2>/dev/null || echo "")
            if [[ -n "$pr_state" ]]; then
                is_merged=true
                info "Branch was squash-merged (PR #${pr_state})"
            fi
        fi
        
        if $is_merged; then
            success "Branch '${TARGET_BRANCH}' has been merged into '${SYNC_BASE}'"
            info "Deleting merged branch..."
            DELETE_FLAG="-d"
        else
            warn "Branch '${TARGET_BRANCH}' has NOT been merged into '${SYNC_BASE}'."
            echo ""
            echo -e "${YELLOW}Unmerged commits:${NC}"
            git log "${SYNC_BASE}..${TARGET_BRANCH}" --oneline 2>/dev/null | while read -r line; do
                echo -e "  ${DIM}${line}${NC}"
            done
            echo ""
            if ! confirm "Delete this branch anyway? (This may lose unmerged work)"; then
                info "Aborted."
                exit 0
            fi
            DELETE_FLAG="-D"
        fi
        
        # Delete the local branch
        run git branch "$DELETE_FLAG" "$TARGET_BRANCH"
        success "Local branch '${TARGET_BRANCH}' deleted"
        
        # Delete remote branch if it exists and branch was merged
        if $is_merged && branch_exists_remote "$TARGET_BRANCH"; then
            info "Deleting remote branch 'origin/${TARGET_BRANCH}'..."
            run git push origin --delete "$TARGET_BRANCH"
            success "Remote branch deleted"
        fi
    fi
    
    # Prune remote-tracking branches
    run git fetch --prune
fi

echo ""
success "Finish complete!"
echo ""
echo -e "You are now on: ${BOLD}$(current_branch)${NC}"
echo ""
