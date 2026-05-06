#!/usr/bin/env bash
# ==============================================================================
# git-start.sh - Start a new feature/bugfix/hotfix branch
# ==============================================================================
# Creates a properly named branch from the latest base branch, enforcing
# your team's branch naming conventions.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] [BRANCH_NAME]

Create a new branch following team naming conventions.

Arguments:
  BRANCH_NAME   Full branch name (e.g., feature/PROJ-123-add-login)
                If omitted, interactive mode will guide you.

Options:
  --type TYPE   Branch type: feature, bugfix, hotfix, docs, refactor
  --ticket ID   Ticket/issue ID (e.g., PROJ-123)
  --desc TEXT   Short description (e.g., add-login-page)
  --from BRANCH Base branch to branch from (default: auto-detect)
  --dry-run     Show what would be done without making changes
  --verbose     Show detailed output
  --help, -h    Show this help message

Examples:
  $(basename "$0") feature/PROJ-123-add-login
  $(basename "$0") --type feature --ticket PROJ-123 --desc add-login
  $(basename "$0")   # interactive mode
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
BRANCH_TYPE=""
TICKET_ID=""
DESCRIPTION=""
FROM_BRANCH=""
FULL_BRANCH_NAME=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --type)   BRANCH_TYPE="$2"; shift 2 ;;
        --ticket) TICKET_ID="$2"; shift 2 ;;
        --desc)   DESCRIPTION="$2"; shift 2 ;;
        --from)   FROM_BRANCH="$2"; shift 2 ;;
        *)
            if [[ -z "$FULL_BRANCH_NAME" ]]; then
                FULL_BRANCH_NAME="$1"
            else
                die "Unexpected argument: $1"
            fi
            shift
            ;;
    esac
done

require_git_repo

header "Create New Branch"

# --------------------------------------------------------------------------
# Determine base branch
# --------------------------------------------------------------------------
if [[ -z "$FROM_BRANCH" ]]; then
    FROM_BRANCH="$(get_base_branch)"
fi
info "Base branch: ${FROM_BRANCH}"

# --------------------------------------------------------------------------
# Build branch name (interactive or from arguments)
# --------------------------------------------------------------------------
if [[ -z "$FULL_BRANCH_NAME" ]]; then
    # Interactive mode
    if [[ -z "$BRANCH_TYPE" ]]; then
        IFS=',' read -ra prefixes <<< "$BRANCH_PREFIXES"
        BRANCH_TYPE="$(select_option "Select branch type:" "${prefixes[@]}")"
    fi

    if [[ -z "$TICKET_ID" ]]; then
        if [[ "$REQUIRE_TICKET_ID" == "true" ]]; then
            while true; do
                read -rp "$(echo -e "${CYAN}Ticket ID (e.g., PROJ-123):${NC} ")" TICKET_ID
                if validate_ticket_id "$TICKET_ID"; then
                    break
                fi
                warn "Invalid ticket ID. Expected pattern: ${TICKET_PATTERN}"
            done
        else
            read -rp "$(echo -e "${CYAN}Ticket ID (optional, press Enter to skip):${NC} ")" TICKET_ID
        fi
    fi

    if [[ -z "$DESCRIPTION" ]]; then
        read -rp "$(echo -e "${CYAN}Short description (use-dashes):${NC} ")" DESCRIPTION
        if [[ -z "$DESCRIPTION" ]]; then
            die "Description is required."
        fi
    fi

    # Normalize description: lowercase, replace spaces with dashes, remove special chars
    DESCRIPTION="$(echo "$DESCRIPTION" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | sed 's/[^a-z0-9-]//g')"

    if [[ -n "$TICKET_ID" ]]; then
        FULL_BRANCH_NAME="${BRANCH_TYPE}/${TICKET_ID}-${DESCRIPTION}"
    else
        FULL_BRANCH_NAME="${BRANCH_TYPE}/${DESCRIPTION}"
    fi
else
    # Full branch name provided - normalize it
    # Extract type and description
    if [[ "$FULL_BRANCH_NAME" == *"/"* ]]; then
        BRANCH_TYPE="${FULL_BRANCH_NAME%%/*}"
        DESCRIPTION="${FULL_BRANCH_NAME#*/}"
        
        # Normalize description: lowercase, replace spaces with dashes, remove special chars
        DESCRIPTION="$(echo "$DESCRIPTION" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | sed 's/[^a-z0-9-]//g')"
        
        # Rebuild branch name
        if [[ "$DESCRIPTION" == *"-"* ]] && validate_ticket_id "${DESCRIPTION%%-*}"; then
            # Has ticket ID at start
            FULL_BRANCH_NAME="${BRANCH_TYPE}/${DESCRIPTION}"
        else
            FULL_BRANCH_NAME="${BRANCH_TYPE}/${DESCRIPTION}"
        fi
    else
        die "Branch name must include a type prefix (e.g., feature/, bugfix/, hotfix/)"
    fi
fi

# --------------------------------------------------------------------------
# Validate branch name
# --------------------------------------------------------------------------
if ! validate_branch_prefix "$FULL_BRANCH_NAME"; then
    die "Branch name '${FULL_BRANCH_NAME}' does not start with an allowed prefix.\nAllowed: ${BRANCH_PREFIXES}"
fi

if [[ "$REQUIRE_TICKET_ID" == "true" ]] && ! validate_ticket_id "$FULL_BRANCH_NAME"; then
    die "Branch name must contain a ticket ID matching: ${TICKET_PATTERN}"
fi

# Check if branch already exists
if branch_exists_local "$FULL_BRANCH_NAME"; then
    die "Branch '${FULL_BRANCH_NAME}' already exists locally."
fi

echo ""
echo -e "Branch to create: ${BOLD}${GREEN}${FULL_BRANCH_NAME}${NC}"
echo -e "Branching from:   ${BOLD}${FROM_BRANCH}${NC}"
echo ""

# --------------------------------------------------------------------------
# Create the branch
# --------------------------------------------------------------------------

# Stash any uncommitted work
stashed=false
if auto_stash; then
    stashed=true
fi

# Fetch latest and switch to base branch
fetch_latest
run git checkout "$FROM_BRANCH"
run git pull origin "$FROM_BRANCH"

# Create and switch to new branch
run git checkout -b "$FULL_BRANCH_NAME"

# Restore stashed changes if any
if $stashed; then
    auto_stash_pop
fi

echo ""
success "Branch '${FULL_BRANCH_NAME}' created and checked out!"
echo ""
echo -e "Next steps:"
echo -e "  ${CYAN}1.${NC} Make your changes"
echo -e "  ${CYAN}2.${NC} Run ${BOLD}git-save.sh${NC} to commit"
echo -e "  ${CYAN}3.${NC} Run ${BOLD}git-push-pr.sh${NC} to push and create a PR"
echo ""
