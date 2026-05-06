#!/usr/bin/env bash
# ==============================================================================
# git-status-report.sh - Quick overview of your Git state
# ==============================================================================
# Shows branch info, ahead/behind status, uncommitted changes, recent
# commits, and open PRs.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Display a comprehensive overview of your Git repository state.

Options:
  --prs           Also show open pull requests (requires gh/glab CLI)
  --all-branches  Show status of all local branches
  --dry-run       Show what would be done without making changes
  --verbose       Show detailed output
  --help, -h      Show this help message
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
SHOW_PRS=false
ALL_BRANCHES=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --prs)          SHOW_PRS=true; shift ;;
        --all-branches) ALL_BRANCHES=true; shift ;;
        *)              die "Unexpected argument: $1" ;;
    esac
done

require_git_repo

BASE="$(get_base_branch)"
CURRENT="$(current_branch)"
REPO_ROOT="$(repo_root)"
REPO_NAME="$(basename "$REPO_ROOT")"

# ==========================================================================
header "Git Status Report: ${REPO_NAME}"
# ==========================================================================

# --------------------------------------------------------------------------
# Branch info
# --------------------------------------------------------------------------
echo -e "${BOLD}Branch${NC}"
echo -e "  Current:  ${GREEN}${CURRENT}${NC}"
echo -e "  Base:     ${BLUE}${BASE}${NC}"

# Remote tracking
TRACKING=$(git rev-parse --abbrev-ref --symbolic-full-name "@{u}" 2>/dev/null || echo "none")
echo -e "  Tracking: ${DIM}${TRACKING}${NC}"

# Ahead/behind
if [[ "$TRACKING" != "none" ]]; then
    AHEAD=$(git rev-list --count "${TRACKING}..HEAD" 2>/dev/null || echo "0")
    BEHIND=$(git rev-list --count "HEAD..${TRACKING}" 2>/dev/null || echo "0")
    echo -e "  Ahead:    ${GREEN}${AHEAD}${NC} commits"
    echo -e "  Behind:   ${RED}${BEHIND}${NC} commits"
fi
echo ""

# --------------------------------------------------------------------------
# Working tree status
# --------------------------------------------------------------------------
echo -e "${BOLD}Working Tree${NC}"

STAGED=$(git diff --cached --name-only 2>/dev/null | wc -l | tr -d ' ')
MODIFIED=$(git diff --name-only 2>/dev/null | wc -l | tr -d ' ')
UNTRACKED=$(git ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')
CONFLICTS=$(git diff --name-only --diff-filter=U 2>/dev/null | wc -l | tr -d ' ')

if [[ $STAGED -eq 0 && $MODIFIED -eq 0 && $UNTRACKED -eq 0 ]]; then
    echo -e "  ${GREEN}Clean — nothing to commit${NC}"
else
    [[ $STAGED -gt 0 ]]    && echo -e "  Staged:     ${GREEN}${STAGED}${NC} files"
    [[ $MODIFIED -gt 0 ]]  && echo -e "  Modified:   ${YELLOW}${MODIFIED}${NC} files"
    [[ $UNTRACKED -gt 0 ]] && echo -e "  Untracked:  ${CYAN}${UNTRACKED}${NC} files"
    [[ $CONFLICTS -gt 0 ]] && echo -e "  Conflicts:  ${RED}${CONFLICTS}${NC} files"
fi
echo ""

# --------------------------------------------------------------------------
# Stash info
# --------------------------------------------------------------------------
STASH_COUNT=$(git stash list 2>/dev/null | wc -l | tr -d ' ')
if [[ $STASH_COUNT -gt 0 ]]; then
    echo -e "${BOLD}Stashes${NC}"
    echo -e "  ${YELLOW}${STASH_COUNT}${NC} stashed change(s)"
    git stash list --format="  %gd: %gs" | head -5
    if [[ $STASH_COUNT -gt 5 ]]; then
        echo -e "  ${DIM}... and $((STASH_COUNT - 5)) more${NC}"
    fi
    echo ""
fi

# --------------------------------------------------------------------------
# Recent commits on this branch
# --------------------------------------------------------------------------
echo -e "${BOLD}Recent Commits (this branch)${NC}"

COMMIT_COUNT=$(git log --oneline "${BASE}..HEAD" 2>/dev/null | wc -l | tr -d ' ')
if [[ $COMMIT_COUNT -eq 0 ]]; then
    echo -e "  ${DIM}No commits ahead of ${BASE}${NC}"
else
    echo -e "  ${COMMIT_COUNT} commit(s) ahead of ${BASE}:"
    git log --oneline --decorate "${BASE}..HEAD" 2>/dev/null | head -10 | while read -r line; do
        echo -e "  ${DIM}${line}${NC}"
    done
    if [[ $COMMIT_COUNT -gt 10 ]]; then
        echo -e "  ${DIM}... and $((COMMIT_COUNT - 10)) more${NC}"
    fi
fi
echo ""

# --------------------------------------------------------------------------
# All branches (optional)
# --------------------------------------------------------------------------
if $ALL_BRANCHES; then
    echo -e "${BOLD}Local Branches${NC}"
    git branch -v --sort=-committerdate | head -15 | while read -r line; do
        if [[ "$line" == \** ]]; then
            echo -e "  ${GREEN}${line}${NC}"
        else
            echo -e "  ${line}"
        fi
    done

    BRANCH_COUNT=$(git branch | wc -l | tr -d ' ')
    if [[ $BRANCH_COUNT -gt 15 ]]; then
        echo -e "  ${DIM}... and $((BRANCH_COUNT - 15)) more branches${NC}"
    fi
    echo ""
fi

# --------------------------------------------------------------------------
# Open PRs (optional)
# --------------------------------------------------------------------------
if $SHOW_PRS; then
    echo -e "${BOLD}Open Pull Requests${NC}"

    PR_TOOL="$(detect_pr_tool)"
    case "$PR_TOOL" in
        gh)
            PR_LIST=$(gh pr list --author "@me" --state open --limit 10 2>/dev/null || echo "")
            if [[ -z "$PR_LIST" ]]; then
                echo -e "  ${DIM}No open PRs${NC}"
            else
                echo "$PR_LIST" | while read -r line; do
                    echo -e "  ${line}"
                done
            fi
            ;;
        glab)
            MR_LIST=$(glab mr list --author "@me" --state opened 2>/dev/null || echo "")
            if [[ -z "$MR_LIST" ]]; then
                echo -e "  ${DIM}No open merge requests${NC}"
            else
                echo "$MR_LIST" | while read -r line; do
                    echo -e "  ${line}"
                done
            fi
            ;;
        *)
            echo -e "  ${DIM}PR CLI not available (install gh or glab)${NC}"
            ;;
    esac
    echo ""
fi

# --------------------------------------------------------------------------
# Quick tips based on state
# --------------------------------------------------------------------------
echo -e "${BOLD}Suggested Actions${NC}"

if [[ $MODIFIED -gt 0 || $UNTRACKED -gt 0 ]]; then
    echo -e "  ${CYAN}>${NC} Run ${BOLD}git-save.sh${NC} to commit your changes"
fi

if [[ "$TRACKING" != "none" ]]; then
    if [[ ${BEHIND:-0} -gt 0 ]]; then
        echo -e "  ${CYAN}>${NC} Run ${BOLD}git-sync.sh${NC} to sync with ${BASE}"
    fi
    if [[ ${AHEAD:-0} -gt 0 && $MODIFIED -eq 0 && $UNTRACKED -eq 0 ]]; then
        echo -e "  ${CYAN}>${NC} Run ${BOLD}git-push-pr.sh${NC} to push and create a PR"
    fi
fi

if [[ $STAGED -eq 0 && $MODIFIED -eq 0 && $UNTRACKED -eq 0 && "$CURRENT" != "$BASE" ]]; then
    echo -e "  ${CYAN}>${NC} Branch is clean. If merged, run ${BOLD}git-cleanup.sh${NC}"
fi

if [[ $CONFLICTS -gt 0 ]]; then
    echo -e "  ${RED}!${NC} Resolve merge conflicts before proceeding"
fi

echo ""
