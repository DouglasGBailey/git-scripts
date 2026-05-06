#!/usr/bin/env bash
# ==============================================================================
# config.sh - Configuration file parser for git-workflow scripts
# ==============================================================================

[[ -n "${_GIT_WORKFLOW_CONFIG_LOADED:-}" ]] && return 0
_GIT_WORKFLOW_CONFIG_LOADED=1

# Default configuration values
BASE_BRANCH="${BASE_BRANCH:-}"
BRANCH_PREFIXES="${BRANCH_PREFIXES:-feature,bugfix,hotfix,docs,refactor}"
COMMIT_PREFIXES="${COMMIT_PREFIXES:-feat,fix,docs,refactor,test,chore,style,perf,ci,build,revert}"
PR_PLATFORM="${PR_PLATFORM:-github}"
DEFAULT_REVIEWERS="${DEFAULT_REVIEWERS:-}"
REQUIRE_TICKET_ID="${REQUIRE_TICKET_ID:-false}"
TICKET_PATTERN="${TICKET_PATTERN:-[A-Z]+-[0-9]+}"

# Config file name
CONFIG_FILE_NAME=".git-workflow.conf"

# ------------------------------------------------------------------------------
# Config file discovery
# Search order: repo root -> home directory -> script directory
# ------------------------------------------------------------------------------
find_config_file() {
    local config_path=""

    # 1. Check current repo root
    local repo_root
    repo_root="$(git rev-parse --show-toplevel 2>/dev/null)"
    if [[ -n "$repo_root" && -f "${repo_root}/${CONFIG_FILE_NAME}" ]]; then
        config_path="${repo_root}/${CONFIG_FILE_NAME}"
    fi

    # 2. Check home directory
    if [[ -z "$config_path" ]]; then
        local home_dir
        home_dir="$(get_home_dir 2>/dev/null || echo "$HOME")"
        if [[ -f "${home_dir}/${CONFIG_FILE_NAME}" ]]; then
            config_path="${home_dir}/${CONFIG_FILE_NAME}"
        fi
    fi

    # 3. Check script directory (where the scripts are installed)
    if [[ -z "$config_path" ]]; then
        local script_dir
        script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
        if [[ -f "${script_dir}/${CONFIG_FILE_NAME}" ]]; then
            config_path="${script_dir}/${CONFIG_FILE_NAME}"
        fi
    fi

    echo "$config_path"
}

# ------------------------------------------------------------------------------
# Parse a config file (simple KEY=VALUE format, ignoring comments/blank lines)
# ------------------------------------------------------------------------------
parse_config_file() {
    local config_file="$1"

    if [[ ! -f "$config_file" ]]; then
        return 1
    fi

    while IFS='=' read -r key value; do
        # Skip empty lines and comments
        [[ -z "$key" || "$key" =~ ^[[:space:]]*# ]] && continue

        # Trim whitespace
        key="$(echo "$key" | xargs)"
        value="$(echo "$value" | xargs)"

        # Remove inline comments (everything after unquoted #)
        value="$(echo "$value" | sed 's/[[:space:]]*#.*//')"

        # Remove surrounding quotes if present
        value="${value%\"}"
        value="${value#\"}"
        value="${value%\'}"
        value="${value#\'}"

        # Export as variable
        case "$key" in
            BASE_BRANCH)       BASE_BRANCH="$value"       ;;
            BRANCH_PREFIXES)   BRANCH_PREFIXES="$value"   ;;
            COMMIT_PREFIXES)   COMMIT_PREFIXES="$value"   ;;
            PR_PLATFORM)       PR_PLATFORM="$value"       ;;
            DEFAULT_REVIEWERS) DEFAULT_REVIEWERS="$value"  ;;
            REQUIRE_TICKET_ID) REQUIRE_TICKET_ID="$value"  ;;
            TICKET_PATTERN)    TICKET_PATTERN="$value"     ;;
        esac
    done < "$config_file"
}

# ------------------------------------------------------------------------------
# Load configuration (auto-discover and parse)
# ------------------------------------------------------------------------------
load_config() {
    local config_file
    config_file="$(find_config_file)"

    if [[ -n "$config_file" ]]; then
        parse_config_file "$config_file"
        if $VERBOSE 2>/dev/null; then
            echo -e "${DIM:-}[CONFIG] Loaded from: ${config_file}${NC:-}" >&2
        fi
    fi
}

# ------------------------------------------------------------------------------
# Display current configuration
# ------------------------------------------------------------------------------
show_config() {
    echo "Current Configuration:"
    echo "  BASE_BRANCH       = ${BASE_BRANCH:-<auto-detect>}"
    echo "  BRANCH_PREFIXES   = ${BRANCH_PREFIXES}"
    echo "  COMMIT_PREFIXES   = ${COMMIT_PREFIXES}"
    echo "  PR_PLATFORM       = ${PR_PLATFORM}"
    echo "  DEFAULT_REVIEWERS = ${DEFAULT_REVIEWERS:-<none>}"
    echo "  REQUIRE_TICKET_ID = ${REQUIRE_TICKET_ID}"
    echo "  TICKET_PATTERN    = ${TICKET_PATTERN}"

    local config_file
    config_file="$(find_config_file)"
    if [[ -n "$config_file" ]]; then
        echo "  Config file       = ${config_file}"
    else
        echo "  Config file       = <none found, using defaults>"
    fi
}
