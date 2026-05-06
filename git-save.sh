#!/usr/bin/env bash
# ==============================================================================
# git-save.sh - Smart commit helper with conventional commit enforcement
# ==============================================================================
# Stages changes and creates commits following conventional commit format,
# with validation and helpful prompts.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] [-- files...]

Stage and commit changes with conventional commit message enforcement.

Options:
  -m MESSAGE    Commit message (e.g., "feat: add login page")
  -a, --all     Stage all changes (tracked and untracked)
  --no-verify   Skip pre-commit hooks
  --amend       Amend the previous commit
  --dry-run     Show what would be done without making changes
  --verbose     Show detailed output
  --help, -h    Show this help message

Conventional commit format:
  <type>(<optional scope>): <description>

  Types: ${COMMIT_PREFIXES:-feat,fix,docs,refactor,test,chore,style,perf,ci,build,revert}

Examples:
  $(basename "$0") -m "feat: add user authentication"
  $(basename "$0") -m "fix(auth): resolve token expiry bug"
  $(basename "$0") -a -m "chore: update dependencies"
  $(basename "$0")   # interactive mode
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

load_config

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
COMMIT_MESSAGE=""
STAGE_ALL=false
NO_VERIFY=false
AMEND=false
FILES=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -m)          COMMIT_MESSAGE="$2"; shift 2 ;;
        -a|--all)    STAGE_ALL=true; shift ;;
        --no-verify) NO_VERIFY=true; shift ;;
        --amend)     AMEND=true; shift ;;
        --)          shift; FILES+=("$@"); break ;;
        *)           FILES+=("$1"); shift ;;
    esac
done

require_git_repo

header "Git Save"

# --------------------------------------------------------------------------
# Show current status
# --------------------------------------------------------------------------
info "Current branch: $(current_branch)"
echo ""

# Show what's changed
STAGED_COUNT=$(git diff --cached --name-only 2>/dev/null | wc -l | tr -d ' ')
UNSTAGED_COUNT=$(git diff --name-only 2>/dev/null | wc -l | tr -d ' ')
UNTRACKED_COUNT=$(git ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')

echo -e "  Staged:    ${GREEN}${STAGED_COUNT}${NC} files"
echo -e "  Unstaged:  ${YELLOW}${UNSTAGED_COUNT}${NC} files"
echo -e "  Untracked: ${CYAN}${UNTRACKED_COUNT}${NC} files"
echo ""

# Check if there's anything to commit
TOTAL=$((STAGED_COUNT + UNSTAGED_COUNT + UNTRACKED_COUNT))
if [[ $TOTAL -eq 0 ]] && ! $AMEND; then
    info "Nothing to commit. Working tree is clean."
    exit 0
fi

# --------------------------------------------------------------------------
# Stage files
# --------------------------------------------------------------------------
if [[ ${#FILES[@]} -gt 0 ]]; then
    # Stage specific files
    info "Staging specified files..."
    for file in "${FILES[@]}"; do
        run git add "$file"
        success "Staged: ${file}"
    done
elif $STAGE_ALL; then
    # Stage everything
    info "Staging all changes..."
    run git add -A
    success "All changes staged"
elif [[ $STAGED_COUNT -eq 0 ]]; then
    # Nothing staged yet — interactive selection
    echo -e "${CYAN}No files staged. What would you like to stage?${NC}"
    echo ""
    echo "  1) All changes (git add -A)"
    echo "  2) All tracked file changes (git add -u)"
    echo "  3) Select files interactively"
    echo "  4) Abort"
    echo ""

    read -rp "$(echo -e "${YELLOW}Select [1-4]: ${NC}")" stage_choice
    case "$stage_choice" in
        1)
            run git add -A
            success "All changes staged"
            ;;
        2)
            run git add -u
            success "Tracked file changes staged"
            ;;
        3)
            # Show files and let user select
            echo ""
            mapfile -t changed_files < <(git status --porcelain | awk '{print $2}')
            if [[ ${#changed_files[@]} -eq 0 ]]; then
                die "No files to stage."
            fi
            echo -e "${CYAN}Changed files:${NC}"
            local_idx=1
            for f in "${changed_files[@]}"; do
                echo "  ${local_idx}) ${f}"
                ((local_idx++))
            done
            echo ""
            read -rp "$(echo -e "${YELLOW}Enter file numbers (comma-separated, e.g., 1,3,5) or 'all': ${NC}")" selections

            if [[ "$selections" == "all" ]]; then
                run git add -A
            else
                IFS=',' read -ra nums <<< "$selections"
                for num in "${nums[@]}"; do
                    num="$(echo "$num" | tr -d ' ')"
                    if [[ "$num" =~ ^[0-9]+$ ]] && (( num >= 1 && num <= ${#changed_files[@]} )); then
                        run git add "${changed_files[$((num-1))]}"
                        success "Staged: ${changed_files[$((num-1))]}"
                    else
                        warn "Skipping invalid selection: ${num}"
                    fi
                done
            fi
            ;;
        4)
            info "Aborted."
            exit 0
            ;;
        *)
            die "Invalid selection."
            ;;
    esac
fi

# Verify something is staged
STAGED_NOW=$(git diff --cached --name-only 2>/dev/null | wc -l | tr -d ' ')
if [[ $STAGED_NOW -eq 0 ]] && ! $AMEND; then
    die "No changes staged for commit."
fi

# --------------------------------------------------------------------------
# Commit message
# --------------------------------------------------------------------------
if [[ -z "$COMMIT_MESSAGE" ]]; then
    echo ""
    info "Conventional commit format: <type>(<scope>): <description>"
    echo -e "  Allowed types: ${DIM}${COMMIT_PREFIXES}${NC}"
    echo ""

    # Show type menu for convenience
    IFS=',' read -ra types <<< "$COMMIT_PREFIXES"
    echo -e "${CYAN}Common types:${NC}"
    echo -e "  ${BOLD}feat${NC}     - A new feature"
    echo -e "  ${BOLD}fix${NC}      - A bug fix"
    echo -e "  ${BOLD}docs${NC}     - Documentation only"
    echo -e "  ${BOLD}refactor${NC} - Code change (no feature/fix)"
    echo -e "  ${BOLD}test${NC}     - Adding/updating tests"
    echo -e "  ${BOLD}chore${NC}    - Maintenance tasks"
    echo ""

    # Auto-generate commit message from branch name
    CURRENT_BRANCH="$(current_branch)"
    AUTO_MESSAGE=""
    if [[ "$CURRENT_BRANCH" == *"/"* ]]; then
        # Extract type and description from branch name
        BRANCH_TYPE="${CURRENT_BRANCH%%/*}"
        BRANCH_DESC="${CURRENT_BRANCH#*/}"
        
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
        # Capitalize first letter using bash
        FIRST_CHAR="${BRANCH_DESC:0:1}"
        REST="${BRANCH_DESC:1}"
        BRANCH_DESC="$(echo "$FIRST_CHAR" | tr '[:lower:]' '[:upper:]')${REST}"
        
        AUTO_MESSAGE="${COMMIT_TYPE}: ${BRANCH_DESC}"
        echo -e "${DIM}Auto-generated from branch name: ${AUTO_MESSAGE}${NC}"
        echo ""
    fi

    while true; do
        if [[ -n "$AUTO_MESSAGE" ]]; then
            read -rp "$(echo -e "${CYAN}Commit message [${AUTO_MESSAGE}]: ${NC}")" COMMIT_MESSAGE
            COMMIT_MESSAGE="${COMMIT_MESSAGE:-$AUTO_MESSAGE}"
        else
            read -rp "$(echo -e "${CYAN}Commit message: ${NC}")" COMMIT_MESSAGE
        fi

        if [[ -z "$COMMIT_MESSAGE" ]]; then
            warn "Commit message cannot be empty."
            continue
        fi

        if validate_commit_prefix "$COMMIT_MESSAGE"; then
            break
        else
            warn "Message must start with a conventional commit prefix."
            echo -e "  Expected format: ${BOLD}<type>: <description>${NC}"
            echo -e "  Example: ${DIM}feat: add user login page${NC}"
            echo ""
            if confirm_yes "Use this message anyway (skip validation)?"; then
                break
            fi
        fi
    done
fi

# Validate the message if provided via -m flag (warning only, not enforced)
if ! validate_commit_prefix "$COMMIT_MESSAGE"; then
    warn "Commit message doesn't follow conventional commit format."
    echo -e "  Expected: ${BOLD}<type>: <description>${NC}"
fi

# --------------------------------------------------------------------------
# Build and execute commit command
# --------------------------------------------------------------------------
COMMIT_ARGS=(git commit)

if $AMEND; then
    COMMIT_ARGS+=(--amend)
fi

if $NO_VERIFY; then
    COMMIT_ARGS+=(--no-verify)
fi

COMMIT_ARGS+=(-m "$COMMIT_MESSAGE")

echo ""
info "Committing..."
if ! run "${COMMIT_ARGS[@]}"; then
    error "Commit failed!"
    echo ""
    echo -e "Possible reasons:"
    echo -e "  - Pre-commit hook failed (run with --no-verify to skip)"
    echo -e "  - No changes staged"
    echo ""
    exit 1
fi

echo ""
success "Changes committed!"
echo ""

# Show the commit
git log --oneline -1
echo ""

echo -e "Next steps:"
echo -e "  ${CYAN}1.${NC} Run ${BOLD}git-push-pr.sh${NC} to push and create a PR"
echo ""
