#!/usr/bin/env bash
# ==============================================================================
# git-hotfix.sh - Emergency production hotfix workflow
# ==============================================================================
# Streamlined workflow for creating, committing, pushing, and PR-ing a
# hotfix branch directly from the base branch (main).
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Emergency hotfix workflow — creates a hotfix branch from the base branch,
guides you through the fix, and creates a PR.

Options:
  --ticket ID     Ticket/issue ID (e.g., PROJ-123)
  --desc TEXT     Short description (e.g., fix-auth-crash)
  --tag VERSION   Tag the release after merge (e.g., v1.2.1)
  --dry-run       Show what would be done without making changes
  --verbose       Show detailed output
  --help, -h      Show this help message

Workflow:
  1. Creates hotfix/<ticket>-<description> branch from base branch
  2. Waits for you to make your fix
  3. Commits with conventional commit format
  4. Pushes and creates a PR
  5. Optionally tags the release

Examples:
  $(basename "$0") --ticket PROJ-456 --desc fix-auth-crash
  $(basename "$0")   # interactive mode
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
TICKET_ID=""
DESCRIPTION=""
TAG_VERSION=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --ticket) TICKET_ID="$2"; shift 2 ;;
        --desc)   DESCRIPTION="$2"; shift 2 ;;
        --tag)    TAG_VERSION="$2"; shift 2 ;;
        *)        die "Unexpected argument: $1" ;;
    esac
done

require_git_repo

BASE="$(get_base_branch)"
CURRENT="$(current_branch)"

header "Emergency Hotfix Workflow"

echo -e "${RED}${BOLD}!! HOTFIX MODE !!${NC}"
echo -e "This creates a branch directly from ${BOLD}${BASE}${NC} for production fixes."
echo ""

# --------------------------------------------------------------------------
# Step 1: Create hotfix branch
# --------------------------------------------------------------------------
header "Step 1: Create Hotfix Branch"

if [[ -z "$TICKET_ID" ]]; then
    read -rp "$(echo -e "${CYAN}Ticket ID (e.g., PROJ-456):${NC} ")" TICKET_ID
fi

if [[ -z "$DESCRIPTION" ]]; then
    read -rp "$(echo -e "${CYAN}Short description (use-dashes):${NC} ")" DESCRIPTION
    if [[ -z "$DESCRIPTION" ]]; then
        die "Description is required for hotfix branches."
    fi
fi

# Normalize description
DESCRIPTION="$(echo "$DESCRIPTION" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | sed 's/[^a-z0-9-]//g')"

if [[ -n "$TICKET_ID" ]]; then
    HOTFIX_BRANCH="hotfix/${TICKET_ID}-${DESCRIPTION}"
else
    HOTFIX_BRANCH="hotfix/${DESCRIPTION}"
fi

echo -e "Hotfix branch: ${BOLD}${RED}${HOTFIX_BRANCH}${NC}"
echo ""

if branch_exists_local "$HOTFIX_BRANCH"; then
    warn "Branch '${HOTFIX_BRANCH}' already exists."
    if confirm "Switch to existing branch?"; then
        run git checkout "$HOTFIX_BRANCH"
    else
        die "Aborted."
    fi
else
    # Stash current work
    stashed=false
    if auto_stash; then
        stashed=true
    fi

    # Create hotfix branch from base
    fetch_latest
    run git checkout "$BASE"
    run git pull origin "$BASE"
    run git checkout -b "$HOTFIX_BRANCH"

    success "Hotfix branch created from ${BASE}"
fi

# --------------------------------------------------------------------------
# Step 2: Wait for the fix
# --------------------------------------------------------------------------
header "Step 2: Make Your Fix"

echo -e "You are now on: ${BOLD}$(current_branch)${NC}"
echo ""
echo -e "Make your changes, then press ${BOLD}Enter${NC} to continue..."
echo -e "(Or press ${BOLD}Ctrl+C${NC} to exit and run this script again later)"
echo ""
read -rp "$(echo -e "${YELLOW}Press Enter when ready to commit...${NC}")"

# Check if there are changes
if is_working_tree_clean; then
    warn "No changes detected."
    if ! confirm "Continue anyway (maybe changes are already staged)?"; then
        info "Make your changes and run this script again."
        exit 0
    fi
fi

# --------------------------------------------------------------------------
# Step 3: Stage and commit
# --------------------------------------------------------------------------
header "Step 3: Commit Hotfix"

# Show what changed
echo -e "${BOLD}Changed files:${NC}"
git status --short
echo ""

# Stage all changes
if confirm "Stage all changes?"; then
    run git add -A
    success "All changes staged"
else
    info "Stage your changes manually, then press Enter."
    read -rp "$(echo -e "${YELLOW}Press Enter when staged...${NC}")"
fi

# Get commit message
echo ""
DEFAULT_MSG="fix: "
if [[ -n "$TICKET_ID" ]]; then
    DEFAULT_MSG="fix(${TICKET_ID}): "
fi

read -rp "$(echo -e "${CYAN}Commit message: ${NC}${DIM}${DEFAULT_MSG}${NC}")" user_msg
if [[ -z "$user_msg" ]]; then
    die "Commit message is required."
fi

# Prepend default prefix if user didn't include one
if validate_commit_prefix "$user_msg"; then
    COMMIT_MSG="$user_msg"
else
    COMMIT_MSG="${DEFAULT_MSG}${user_msg}"
    info "Using: ${COMMIT_MSG}"
fi

run git commit -m "$COMMIT_MSG"
success "Changes committed"

# --------------------------------------------------------------------------
# Step 4: Push and create PR
# --------------------------------------------------------------------------
header "Step 4: Push & Create PR"

if confirm "Push and create a pull request?"; then
    run git push -u origin "$HOTFIX_BRANCH"
    success "Branch pushed"

    PR_TOOL="$(detect_pr_tool)"
    if [[ "$PR_TOOL" != "none" ]]; then
        PR_TITLE="HOTFIX: ${COMMIT_MSG}"
        PR_BODY="## Hotfix

**Priority**: High
**Branch**: \`${HOTFIX_BRANCH}\`

### Changes
$(git log --oneline "${BASE}..HEAD" --pretty=format:"- %s")

### Checklist
- [ ] Fix verified locally
- [ ] No side effects introduced
- [ ] Ready for immediate merge
"

        case "$PR_TOOL" in
            gh)
                if ! $DRY_RUN; then
                    PR_URL=$(gh pr create --base "$BASE" --title "$PR_TITLE" --body "$PR_BODY" --label "critical" 2>&1 || echo "")
                    if [[ -n "$PR_URL" ]]; then
                        success "PR created: ${PR_URL}"
                        if copy_to_clipboard "$PR_URL" 2>/dev/null; then
                            info "URL copied to clipboard"
                        fi
                    fi
                fi
                ;;
            glab)
                if ! $DRY_RUN; then
                    PR_URL=$(glab mr create --source-branch "$HOTFIX_BRANCH" --target-branch "$BASE" --title "$PR_TITLE" --description "$PR_BODY" 2>&1 || echo "")
                    if [[ -n "$PR_URL" ]]; then
                        success "MR created: ${PR_URL}"
                    fi
                fi
                ;;
        esac
    else
        warn "No PR CLI found. Please create a PR manually."
        echo -e "  Push URL: ${BOLD}origin/${HOTFIX_BRANCH}${NC} -> ${BOLD}${BASE}${NC}"
    fi
else
    info "Skipped push. Run 'git-push-pr.sh' when ready."
fi

# --------------------------------------------------------------------------
# Step 5: Tag (optional)
# --------------------------------------------------------------------------
if [[ -n "$TAG_VERSION" ]]; then
    header "Step 5: Tag Release"
    echo -e "Tag version: ${BOLD}${TAG_VERSION}${NC}"

    if confirm "Create tag after merge?"; then
        info "Remember to tag after the PR is merged:"
        echo -e "  ${BOLD}git checkout ${BASE} && git pull && git tag -a ${TAG_VERSION} -m \"Hotfix ${TAG_VERSION}\" && git push origin ${TAG_VERSION}${NC}"
    fi
fi

echo ""
header "Hotfix Complete"
echo -e "Branch: ${BOLD}${HOTFIX_BRANCH}${NC}"
echo -e "Status: Pushed and PR created (pending review)"
echo ""
echo -e "${YELLOW}Remember:${NC} Get this reviewed and merged ASAP!"
echo ""
