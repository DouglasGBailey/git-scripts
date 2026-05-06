#!/usr/bin/env bash
# ==============================================================================
# git-push-pr.sh - Push branch and create a pull request
# ==============================================================================
# Pushes the current branch to remote and creates a PR via the configured
# platform CLI (GitHub CLI, GitLab CLI, or Bitbucket API).
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Push branch to remote and create a pull request.

Options:
  --title TEXT      PR title (default: generated from branch name)
  --body TEXT       PR body/description
  --base BRANCH     Target branch for the PR (default: auto-detect)
  --reviewer USER   Add reviewer (can be specified multiple times)
  --draft           Create as draft PR
  --no-push         Skip pushing (assume branch is already pushed)
  --open            Open PR URL in browser after creation
  --wait            Wait for PR to be merged, then auto-cleanup
  --dry-run         Show what would be done without making changes
  --verbose         Show detailed output
  --help, -h        Show this help message

Supported platforms:
  - GitHub  (requires: gh cli)
  - GitLab  (requires: glab cli)

Examples:
  $(basename "$0")
  $(basename "$0") --title "Add login feature" --reviewer @johndoe
  $(basename "$0") --draft --open
  $(basename "$0") --wait  # Wait for merge and auto-cleanup
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
PR_TITLE=""
PR_BODY=""
PR_BASE=""
REVIEWERS=()
IS_DRAFT=false
NO_PUSH=false
OPEN_AFTER=true
WAIT_FOR_MERGE=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --title)    PR_TITLE="$2"; shift 2 ;;
        --body)     PR_BODY="$2"; shift 2 ;;
        --base)     PR_BASE="$2"; shift 2 ;;
        --reviewer) REVIEWERS+=("$2"); shift 2 ;;
        --draft)    IS_DRAFT=true; shift ;;
        --no-push)  NO_PUSH=true; shift ;;
        --open)     OPEN_AFTER=true; shift ;;
        --wait)     WAIT_FOR_MERGE=true; shift ;;
        *)          die "Unexpected argument: $1" ;;
    esac
done

require_git_repo

CURRENT="$(current_branch)"
if [[ -z "$CURRENT" ]]; then
    die "Cannot determine current branch."
fi

if [[ -z "$PR_BASE" ]]; then
    PR_BASE="$(get_base_branch)"
fi

header "Push & Create Pull Request"

echo -e "Branch:  ${BOLD}${CURRENT}${NC}"
echo -e "Target:  ${BOLD}${PR_BASE}${NC}"
echo ""

# Prevent creating PR from base branch
if [[ "$CURRENT" == "$PR_BASE" ]]; then
    die "You are on the base branch (${PR_BASE}). Switch to a feature branch first."
fi

# --------------------------------------------------------------------------
# Check for unpushed commits
# --------------------------------------------------------------------------
UNPUSHED=$(git log "origin/${CURRENT}..HEAD" --oneline 2>/dev/null || echo "NEW")

if [[ "$UNPUSHED" == "NEW" ]]; then
    info "Branch has not been pushed to remote yet."
elif [[ -n "$UNPUSHED" ]]; then
    info "Unpushed commits:"
    echo "$UNPUSHED" | while read -r line; do
        echo -e "  ${DIM}${line}${NC}"
    done
    echo ""
fi

# --------------------------------------------------------------------------
# Push to remote
# --------------------------------------------------------------------------
if ! $NO_PUSH; then
    info "Pushing '${CURRENT}' to remote..."
    run git push -u origin "$CURRENT"
    success "Branch pushed to remote"
    echo ""
fi

# --------------------------------------------------------------------------
# Generate PR title from branch name if not provided
# --------------------------------------------------------------------------
if [[ -z "$PR_TITLE" ]]; then
    # Extract description from branch name: feature/PROJ-123-add-login -> PROJ-123 add login
    PR_TITLE="$(echo "$CURRENT" | sed 's|^[^/]*/||' | tr '-' ' ')"

    # Capitalize first letter using bash
    FIRST_CHAR="${PR_TITLE:0:1}"
    REST="${PR_TITLE:1}"
    PR_TITLE="$(echo "$FIRST_CHAR" | tr '[:lower:]' '[:upper:]')${REST}"

    info "Generated PR title: ${PR_TITLE}"
    echo ""
    new_title="$(prompt_with_default "PR title" "$PR_TITLE")"
    PR_TITLE="$new_title"
fi

# --------------------------------------------------------------------------
# Generate PR body if not provided
# --------------------------------------------------------------------------
if [[ -z "$PR_BODY" ]]; then
    # Build body from commit log
    COMMITS=$(git log "origin/${PR_BASE}..HEAD" --pretty=format:"- %s" 2>/dev/null || echo "- Initial commit")

    # Extract ticket ID from branch name if present
    TICKET=""
    if [[ "$CURRENT" =~ ($TICKET_PATTERN) ]]; then
        TICKET="${BASH_REMATCH[1]}"
    fi

    PR_BODY="## Summary

${COMMITS}
"

    if [[ -n "$TICKET" ]]; then
        PR_BODY+="
## Ticket

${TICKET}
"
    fi

    PR_BODY+="
## Checklist

- [ ] Code follows project conventions
- [ ] Tests added/updated
- [ ] Documentation updated (if needed)
- [ ] Self-reviewed the changes
"
fi

# --------------------------------------------------------------------------
# Add default reviewers from config
# --------------------------------------------------------------------------
if [[ ${#REVIEWERS[@]} -eq 0 && -n "$DEFAULT_REVIEWERS" ]]; then
    IFS=',' read -ra config_reviewers <<< "$DEFAULT_REVIEWERS"
    for reviewer in "${config_reviewers[@]}"; do
        reviewer="$(echo "$reviewer" | xargs | sed 's/^@//')"
        if [[ -n "$reviewer" ]]; then
            REVIEWERS+=("$reviewer")
        fi
    done
fi

# --------------------------------------------------------------------------
# Create PR based on platform
# --------------------------------------------------------------------------
PR_TOOL="$(detect_pr_tool)"

if [[ "$PR_TOOL" == "none" ]]; then
    if [[ "$PR_PLATFORM" == "github" ]]; then
        die "GitHub CLI (gh) is not installed.\nInstall it: https://cli.github.com/"
    elif [[ "$PR_PLATFORM" == "gitlab" ]]; then
        die "GitLab CLI (glab) is not installed.\nInstall it: https://gitlab.com/gitlab-org/cli"
    else
        die "No PR CLI tool found. Install gh (GitHub) or glab (GitLab)."
    fi
fi

info "Creating pull request via ${PR_TOOL}..."
echo ""

PR_URL=""

case "$PR_TOOL" in
    gh)
        GH_CMD="gh pr create --base \"${PR_BASE}\" --title \"${PR_TITLE}\" --body \"${PR_BODY}\""

        if $IS_DRAFT; then
            GH_CMD+=" --draft"
        fi

        for reviewer in "${REVIEWERS[@]+"${REVIEWERS[@]}"}"; do
            GH_CMD+=" --reviewer \"${reviewer}\""
        done

        # Extract branch prefix for labeling
        BRANCH_PREFIX="${CURRENT%%/*}"
        case "$BRANCH_PREFIX" in
            feature)  GH_CMD+=" --label \"enhancement\"" 2>/dev/null || true ;;
            bugfix)   GH_CMD+=" --label \"bug\"" 2>/dev/null || true ;;
            hotfix)   GH_CMD+=" --label \"critical\"" 2>/dev/null || true ;;
            docs)     GH_CMD+=" --label \"documentation\"" 2>/dev/null || true ;;
        esac

        if $DRY_RUN; then
            echo -e "${DIM}[DRY-RUN] ${GH_CMD}${NC}"
        else
            PR_URL=$(eval "$GH_CMD" 2>&1) || {
                # gh pr create may fail if PR already exists
                if echo "$PR_URL" | grep -q "already exists"; then
                    warn "A PR for this branch already exists."
                    PR_URL=$(gh pr view "$CURRENT" --json url -q .url 2>/dev/null || echo "")
                else
                    die "Failed to create PR: ${PR_URL}"
                fi
            }
        fi
        ;;

    glab)
        GLAB_CMD="glab mr create --source-branch \"${CURRENT}\" --target-branch \"${PR_BASE}\" --title \"${PR_TITLE}\" --description \"${PR_BODY}\""

        if $IS_DRAFT; then
            GLAB_CMD+=" --draft"
        fi

        for reviewer in "${REVIEWERS[@]+"${REVIEWERS[@]}"}"; do
            GLAB_CMD+=" --reviewer \"${reviewer}\""
        done

        if $DRY_RUN; then
            echo -e "${DIM}[DRY-RUN] ${GLAB_CMD}${NC}"
        else
            PR_URL=$(eval "$GLAB_CMD" 2>&1) || {
                die "Failed to create merge request: ${PR_URL}"
            }
        fi
        ;;
esac

echo ""
if [[ -n "$PR_URL" ]]; then
    success "Pull request created!"
    echo ""
    echo -e "  URL: ${BOLD}${PR_URL}${NC}"
    echo ""

    # Copy URL to clipboard
    if copy_to_clipboard "$PR_URL" 2>/dev/null; then
        info "URL copied to clipboard"
    fi

    # Open in browser if requested
    if $OPEN_AFTER; then
        open_url "$PR_URL"
    fi

    # Wait for merge and auto-cleanup if requested
    if $WAIT_FOR_MERGE && [[ "$PR_TOOL" == "gh" ]]; then
        echo ""
        info "Waiting for PR to be merged (max 20 attempts, 5 seconds apart)..."
        echo -e "${DIM}Press Ctrl+C to cancel${NC}"
        echo ""

        MAX_ATTEMPTS=20
        ATTEMPT=0
        LAST_STATE=""

        while [[ $ATTEMPT -lt $MAX_ATTEMPTS ]]; do
            ATTEMPT=$((ATTEMPT + 1))
            PR_STATE=$(gh pr view "$CURRENT" --json state -q '.state' 2>/dev/null || echo "unknown")

            # Show state change
            if [[ "$PR_STATE" != "$LAST_STATE" ]]; then
                echo ""
                info "Attempt ${ATTEMPT}/${MAX_ATTEMPTS}: PR state is ${PR_STATE}"
                LAST_STATE="$PR_STATE"
            else
                echo -ne "${DIM}Attempt ${ATTEMPT}/${MAX_ATTEMPTS}: Waiting...\\r${NC}"
            fi

            if [[ "$PR_STATE" == "MERGED" ]]; then
                echo ""
                success "PR has been merged!"
                echo ""
                info "Running cleanup..."
                echo ""
                "${SCRIPT_DIR}/git-cleanup.sh"
                break
            elif [[ "$PR_STATE" == "CLOSED" ]]; then
                echo ""
                warn "PR was closed without merging. Skipping cleanup."
                break
            elif [[ "$PR_STATE" == "unknown" ]]; then
                echo ""
                warn "Unable to determine PR state. Stopping wait."
                break
            fi

            # Sleep before next attempt (unless this was the last attempt)
            if [[ $ATTEMPT -lt $MAX_ATTEMPTS ]]; then
                sleep 5
            fi
        done

        if [[ $ATTEMPT -eq $MAX_ATTEMPTS ]] && [[ "$PR_STATE" != "MERGED" ]]; then
            echo ""
            info "Max attempts (${MAX_ATTEMPTS}) reached. PR not merged yet."
            echo -e "${DIM}Run 'git-cleanup' manually after the PR is merged.${NC}"
            echo ""
        fi
    fi
else
    if ! $DRY_RUN; then
        success "PR command executed. Check your platform for the PR."
    fi
fi

echo ""
exit 0
