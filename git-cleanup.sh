#!/usr/bin/env bash
# ==============================================================================
# git-cleanup.sh - Post-merge branch cleanup
# ==============================================================================
# Switches back to base branch, pulls latest, deletes merged local branches,
# and prunes stale remote-tracking branches.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Clean up after a branch has been merged.

Options:
  --branch NAME   Specific branch to delete (default: current branch)
  --all           Delete ALL merged branches (not just current)
  --prune-only    Only prune stale remote-tracking branches
  --dry-run       Show what would be done without making changes
  --verbose       Show detailed output
  --help, -h      Show this help message

What it does:
  1. Switches to the base branch
  2. Pulls latest changes
  3. Deletes the merged local branch
  4. Prunes stale remote-tracking branches
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
TARGET_BRANCH=""
CLEAN_ALL=false
PRUNE_ONLY=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --branch)     TARGET_BRANCH="$2"; shift 2 ;;
        --all)        CLEAN_ALL=true; shift ;;
        --prune-only) PRUNE_ONLY=true; shift ;;
        *)            die "Unexpected argument: $1" ;;
    esac
done

require_git_repo

BASE="$(get_base_branch)"
CURRENT="$(current_branch)"

header "Branch Cleanup"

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
# Clean all merged branches
# --------------------------------------------------------------------------
if $CLEAN_ALL; then
    info "Finding all merged branches..."

    # Switch to base branch first
    if [[ "$CURRENT" != "$BASE" ]]; then
        run git checkout "$BASE"
    fi
    run git pull origin "$BASE"

    # Find merged branches (excluding base branch and current)
    MERGED_BRANCHES=$(git branch --merged "$BASE" | grep -v "^\*" | grep -v "$BASE" | sed 's/^[[:space:]]*//' || true)

    if [[ -z "$MERGED_BRANCHES" ]]; then
        info "No merged branches to clean up."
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

    # Prune remote-tracking branches
    info "Pruning stale remote-tracking branches..."
    run git fetch --prune

    echo ""
    success "All merged branches cleaned up!"
    exit 0
fi

# --------------------------------------------------------------------------
# Clean specific branch (default: current branch)
# --------------------------------------------------------------------------
if [[ -z "$TARGET_BRANCH" ]]; then
    TARGET_BRANCH="$CURRENT"
fi

# If already on the base branch (no explicit --branch), clean any merged branches
if [[ "$TARGET_BRANCH" == "$BASE" ]]; then
    run git pull origin "$BASE"

    MERGED_BRANCHES=$(git branch --merged "$BASE" | grep -v "^\*" | grep -v "$BASE" | sed 's/^[[:space:]]*//' || true)

    if [[ -z "$MERGED_BRANCHES" ]]; then
        info "Already on base branch (${BASE}). No merged branches to clean up."
        run git fetch --prune
        success "Cleanup complete!"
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
    success "Cleanup complete!"
    exit 0
fi

echo -e "Branch to delete: ${BOLD}${RED}${TARGET_BRANCH}${NC}"
echo -e "Switching to:     ${BOLD}${BASE}${NC}"
echo ""

# Switch to base branch first so we can pull latest before checking merge status
if [[ "$CURRENT" == "$TARGET_BRANCH" ]]; then
    stashed=false
    if auto_stash; then
        stashed=true
    fi
    run git checkout "$BASE"
fi

# Pull latest on base branch BEFORE checking merge status
run git pull origin "$BASE"

# Check if branch has been merged (regular merge or rebase merge)
is_merged=false
if git branch --merged "$BASE" 2>/dev/null | grep -q "$TARGET_BRANCH"; then
    is_merged=true
fi

# Check for squash merge via GitHub CLI (squash merges aren't detected by git branch --merged)
if ! $is_merged && command -v gh &>/dev/null; then
    pr_state=$(gh pr list --head "$TARGET_BRANCH" --state merged --json number -q '.[0].number' 2>/dev/null || echo "")
    if [[ -n "$pr_state" ]]; then
        is_merged=true
        info "Branch was squash-merged (PR #${pr_state})"
    fi
fi

if $is_merged; then
    success "Branch has been merged into ${BASE}"
    info "Deleting merged branch..."
    DELETE_FLAG="-d"  # Safe delete for merged branches
else
    warn "Branch '${TARGET_BRANCH}' has NOT been merged into '${BASE}'."
    echo ""
    echo -e "${YELLOW}Unmerged commits:${NC}"
    git log "${BASE}..${TARGET_BRANCH}" --oneline 2>/dev/null | while read -r line; do
        echo -e "  ${DIM}${line}${NC}"
    done
    echo ""
    if ! confirm "Delete this branch anyway? (This may lose unmerged work)"; then
        info "Aborted."
        exit 0
    fi
    DELETE_FLAG="-D"  # Force delete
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

# Prune remote-tracking branches
run git fetch --prune

echo ""
success "Cleanup complete!"
echo ""
echo -e "You are now on: ${BOLD}$(current_branch)${NC}"
echo ""
