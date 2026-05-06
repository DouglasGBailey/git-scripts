#!/usr/bin/env bash
# ==============================================================================
# common.sh - Shared utility functions for git-workflow scripts
# ==============================================================================

# Prevent double-sourcing
[[ -n "${_GIT_WORKFLOW_COMMON_LOADED:-}" ]] && return 0
_GIT_WORKFLOW_COMMON_LOADED=1

# ------------------------------------------------------------------------------
# Color & Formatting (auto-disabled when not a TTY)
# ------------------------------------------------------------------------------
if [[ -t 1 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    BOLD='\033[1m'
    DIM='\033[2m'
    NC='\033[0m'  # No Color / Reset
else
    RED='' GREEN='' YELLOW='' BLUE='' CYAN='' BOLD='' DIM='' NC=''
fi

# ------------------------------------------------------------------------------
# Logging helpers
# ------------------------------------------------------------------------------
info()    { echo -e "${BLUE}[INFO]${NC} $*"; }
success() { echo -e "${GREEN}[OK]${NC} $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $*" >&2; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }
die()     { error "$@"; exit 1; }

header() {
    echo ""
    echo -e "${BOLD}${CYAN}── $* ──${NC}"
    echo ""
}

# ------------------------------------------------------------------------------
# Dry-run / Verbose support
# ------------------------------------------------------------------------------
DRY_RUN=false
VERBOSE=false

# Run a command, respecting --dry-run
run() {
    if $DRY_RUN; then
        echo -e "${DIM}[DRY-RUN] $*${NC}"
        return 0
    fi
    if $VERBOSE; then
        echo -e "${DIM}[RUN] $*${NC}"
    fi
    "$@"
}

# Parse common flags from any script's arguments.
# Call: parse_common_flags "$@"   — sets DRY_RUN / VERBOSE and returns
# remaining args via REMAINING_ARGS array.
parse_common_flags() {
    REMAINING_ARGS=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run)  DRY_RUN=true ;;
            --verbose)  VERBOSE=true ;;
            --help|-h)  show_help; exit 0 ;;
            *)          REMAINING_ARGS+=("$1") ;;
        esac
        shift
    done
}

# Placeholder — each script should override show_help before calling
# parse_common_flags so that --help works.
show_help() {
    echo "Usage: $(basename "$0") [--dry-run] [--verbose] [--help]"
}

# ------------------------------------------------------------------------------
# Git helpers
# ------------------------------------------------------------------------------

# Ensure we are inside a git repository
require_git_repo() {
    git rev-parse --is-inside-work-tree &>/dev/null \
        || die "Not inside a Git repository. Please cd into one first."
}

# Return the current branch name
current_branch() {
    git symbolic-ref --short HEAD 2>/dev/null
}

# Return the repo root directory
repo_root() {
    git rev-parse --show-toplevel 2>/dev/null
}

# Check if the working tree is clean (no uncommitted changes)
is_working_tree_clean() {
    git diff --quiet --exit-code 2>/dev/null && git diff --cached --quiet --exit-code 2>/dev/null
}

# Check if a branch exists locally
branch_exists_local() {
    git show-ref --verify --quiet "refs/heads/$1" 2>/dev/null
}

# Check if a branch exists on the remote
branch_exists_remote() {
    local remote="${2:-origin}"
    git ls-remote --heads "$remote" "$1" 2>/dev/null | grep -q "$1"
}

# Fetch latest from remote (with pruning)
fetch_latest() {
    local remote="${1:-origin}"
    info "Fetching latest from ${remote}..."
    run git fetch "$remote" --prune
}

# Get default base branch (from config or fallback to main/master)
get_base_branch() {
    # Check workflow config first
    if [[ -n "${BASE_BRANCH:-}" ]]; then
        echo "$BASE_BRANCH"
        return
    fi
    # Detect main vs master
    if branch_exists_local "main" || branch_exists_remote "main"; then
        echo "main"
    elif branch_exists_local "master" || branch_exists_remote "master"; then
        echo "master"
    else
        echo "main"
    fi
}

# Stash uncommitted changes if working tree is dirty
auto_stash() {
    if ! is_working_tree_clean; then
        warn "You have uncommitted changes. Stashing them..."
        run git stash push -m "git-workflow-auto-stash-$(date +%Y%m%d%H%M%S)"
        return 0  # stashed
    fi
    return 1  # nothing to stash
}

# Pop the most recent stash if it was created by auto_stash
auto_stash_pop() {
    local latest_stash
    latest_stash=$(git stash list --max-count=1 2>/dev/null)
    if [[ "$latest_stash" == *"git-workflow-auto-stash"* ]]; then
        info "Restoring auto-stashed changes..."
        run git stash pop
    fi
}

# ------------------------------------------------------------------------------
# Validation helpers
# ------------------------------------------------------------------------------

# Validate branch name against allowed prefixes
validate_branch_prefix() {
    local branch="$1"
    local allowed="${BRANCH_PREFIXES:-feature,bugfix,hotfix,docs,refactor}"

    IFS=',' read -ra prefixes <<< "$allowed"
    for prefix in "${prefixes[@]}"; do
        if [[ "$branch" == "${prefix}/"* ]]; then
            return 0
        fi
    done
    return 1
}

# Validate conventional commit message prefix
validate_commit_prefix() {
    local message="$1"
    local allowed="${COMMIT_PREFIXES:-feat,fix,docs,refactor,test,chore,style,perf,ci,build,revert}"

    IFS=',' read -ra prefixes <<< "$allowed"
    for prefix in "${prefixes[@]}"; do
        if [[ "$message" =~ ^${prefix}(\(.+\))?:\ .+ ]]; then
            return 0
        fi
    done
    return 1
}

# Validate that a ticket ID is present in a string
validate_ticket_id() {
    local text="$1"
    local pattern="${TICKET_PATTERN:-[A-Z]+-[0-9]+}"

    if [[ "$text" =~ $pattern ]]; then
        return 0
    fi
    return 1
}

# ------------------------------------------------------------------------------
# User interaction
# ------------------------------------------------------------------------------

# Prompt for yes/no confirmation.
# Usage: confirm "Prompt text" ["Y"|"N"]
# Second parameter sets the default when user presses Enter (default: "N").
# Returns 0 for yes, 1 for no.
confirm() {
    local prompt="${1:-Continue?}"
    local default="${2:-N}"
    local answer
    local default_display
    if [[ "$default" == "Y" ]]; then
        default_display="Y/n"
    else
        default_display="y/N"
    fi
    read -rp "$(echo -e "${YELLOW}${prompt} [${default_display}]: ${NC}")" answer
    if [[ -z "$answer" ]]; then
        answer="$default"
    fi
    case "$answer" in
        [yY]|[yY][eE][sS]) return 0 ;;
        *) return 1 ;;
    esac
}

# Prompt for yes/no confirmation (default: Yes).
# Usage: confirm_yes "Prompt text"
# Returns 0 for yes, 1 for no.
confirm_yes() {
    local prompt="${1:-Continue?}"
    confirm "$prompt" "Y"
}

# Prompt for input with a default value
prompt_with_default() {
    local prompt="$1"
    local default="$2"
    local answer
    read -rp "$(echo -e "${CYAN}${prompt}${NC} [${default}]: ")" answer
    echo "${answer:-$default}"
}

# Display a numbered menu and return the selection
select_option() {
    local prompt="$1"
    shift
    local options=("$@")

    echo -e "${CYAN}${prompt}${NC}"
    local i=1
    for opt in "${options[@]}"; do
        echo "  ${i}) ${opt}"
        ((i++))
    done

    local choice
    while true; do
        read -rp "$(echo -e "${YELLOW}Select [1-${#options[@]}]: ${NC}")" choice
        if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#options[@]} )); then
            echo "${options[$((choice-1))]}"
            return 0
        fi
        warn "Invalid selection. Please try again."
    done
}
