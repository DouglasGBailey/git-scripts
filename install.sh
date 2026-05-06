#!/usr/bin/env bash
# ==============================================================================
# install.sh - Install git-workflow scripts
# ==============================================================================
# Adds scripts to your PATH via symlinks or git aliases, making them
# accessible as 'git start', 'git sync', etc.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Install git-workflow scripts for easy access.

Options:
  --method METHOD   Installation method: symlink, alias, copy (default: symlink)
  --prefix PATH     Installation prefix (default: /usr/local/bin or ~/bin)
  --uninstall       Remove installed scripts
  --dry-run         Show what would be done without making changes
  --verbose         Show detailed output
  --help, -h        Show this help message

Methods:
  symlink   Create symlinks in a PATH directory (recommended)
  alias     Register as git aliases (git start, git sync, etc.)
  copy      Copy scripts to a PATH directory

After installation, use scripts as:
  git-start    or   git start    (alias method)
  git-sync     or   git sync
  git-save     or   git save
  etc.
EOF
}

parse_common_flags "$@"
set -- "${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}"

# --------------------------------------------------------------------------
# Parse script-specific arguments
# --------------------------------------------------------------------------
INSTALL_METHOD="symlink"
INSTALL_PREFIX=""
UNINSTALL=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --method)    INSTALL_METHOD="$2"; shift 2 ;;
        --prefix)    INSTALL_PREFIX="$2"; shift 2 ;;
        --uninstall) UNINSTALL=true; shift ;;
        *)           die "Unexpected argument: $1" ;;
    esac
done

# Script name -> git alias mapping (Bash 3.2 compatible)
SCRIPTS=(
    "git-setup.sh:setup"
    "git-start.sh:start"
    "git-sync.sh:sync"
    "git-save.sh:save"
    "git-push-pr.sh:push-pr"
    "git-cleanup.sh:cleanup"
    "git-finish.sh:finish"
    "git-status-report.sh:status-report"
    "git-hotfix.sh:hotfix"
    "git-switch.sh:switch"
    "git-create-repo.sh:create-repo"
    "git-full.sh:full"
    "git-full-create-repo.sh:full-create-repo"
)

# Determine install prefix
if [[ -z "$INSTALL_PREFIX" ]]; then
    if [[ -d "/usr/local/bin" && -w "/usr/local/bin" ]]; then
        INSTALL_PREFIX="/usr/local/bin"
    elif [[ -d "${HOME}/bin" ]]; then
        INSTALL_PREFIX="${HOME}/bin"
    elif [[ -d "${HOME}/.local/bin" ]]; then
        INSTALL_PREFIX="${HOME}/.local/bin"
    else
        INSTALL_PREFIX="${HOME}/bin"
    fi
fi

# --------------------------------------------------------------------------
# Uninstall
# --------------------------------------------------------------------------
if $UNINSTALL; then
    header "Uninstalling Git Workflow Scripts"

    for item in "${SCRIPTS[@]}"; do
        script="${item%%:*}"
        alias_name="${item#*:}"
        script_name="${script%.sh}"

        # Remove symlinks/copies
        target="${INSTALL_PREFIX}/${script_name}"
        if [[ -L "$target" || -f "$target" ]]; then
            run rm -f "$target"
            success "Removed: ${target}"
        fi

        # Remove git aliases
        if git config --global --get "alias.${alias_name}" &>/dev/null; then
            run git config --global --unset "alias.${alias_name}"
            success "Removed alias: git ${alias_name}"
        fi
    done

    success "Uninstall complete!"
    exit 0
fi

# --------------------------------------------------------------------------
# Install
# --------------------------------------------------------------------------
header "Installing Git Workflow Scripts"

# Ensure GitHub CLI is installed
if ! has_gh_cli; then
    if [[ "$DRY_RUN" == "true" ]]; then
        info "GitHub CLI (gh) is missing. Would attempt to install."
        install_gh
    elif confirm "GitHub CLI (gh) is required but not found. Install it now?"; then
        install_gh
    else
        warn "GitHub CLI is missing. Some features (like PR creation) will not work."
    fi
fi

echo -e "Method:  ${BOLD}${INSTALL_METHOD}${NC}"
echo -e "Source:  ${BOLD}${SCRIPT_DIR}${NC}"
if [[ "$INSTALL_METHOD" != "alias" ]]; then
    echo -e "Target:  ${BOLD}${INSTALL_PREFIX}${NC}"
fi
echo ""

# Ensure scripts are executable
info "Setting script permissions..."
for item in "${SCRIPTS[@]}"; do
    script="${item%%:*}"
    chmod +x "${SCRIPT_DIR}/${script}"
done
chmod +x "${SCRIPT_DIR}/lib/"*.sh
success "Scripts are executable"
echo ""

case "$INSTALL_METHOD" in
    # ------------------------------------------------------------------
    symlink)
        # Create target directory if needed
        if [[ ! -d "$INSTALL_PREFIX" ]]; then
            info "Creating directory: ${INSTALL_PREFIX}"
            run mkdir -p "$INSTALL_PREFIX"
        fi

        for item in "${SCRIPTS[@]}"; do
            script="${item%%:*}"
            script_name="${script%.sh}"
            target="${INSTALL_PREFIX}/${script_name}"

            # Remove existing symlink/file
            if [[ -L "$target" || -f "$target" ]]; then
                run rm -f "$target"
            fi

            run ln -s "${SCRIPT_DIR}/${script}" "$target"
            success "Linked: ${script_name} -> ${SCRIPT_DIR}/${script}"
        done

        # Check if prefix is in PATH
        if [[ ":$PATH:" != *":${INSTALL_PREFIX}:"* ]]; then
            echo ""
            warn "${INSTALL_PREFIX} is not in your PATH."
            echo ""
            echo -e "Add this to your shell profile (~/.bashrc, ~/.zshrc, etc.):"
            echo -e "  ${BOLD}export PATH=\"${INSTALL_PREFIX}:\$PATH\"${NC}"
        fi
        ;;

    # ------------------------------------------------------------------
    alias)
        for item in "${SCRIPTS[@]}"; do
            script="${item%%:*}"
            alias_name="${item#*:}"
            run git config --global "alias.${alias_name}" "\"!bash ${SCRIPT_DIR}/${script}\""
            success "Alias: git ${alias_name} -> ${script}"
        done

        echo ""
        info "Scripts available as git subcommands:"
        for item in "${SCRIPTS[@]}"; do
            alias_name="${item#*:}"
            echo -e "  ${BOLD}git ${alias_name}${NC}"
        done
        ;;

    # ------------------------------------------------------------------
    copy)
        if [[ ! -d "$INSTALL_PREFIX" ]]; then
            info "Creating directory: ${INSTALL_PREFIX}"
            run mkdir -p "$INSTALL_PREFIX"
        fi

        for item in "${SCRIPTS[@]}"; do
            script="${item%%:*}"
            script_name="${script%.sh}"
            target="${INSTALL_PREFIX}/${script_name}"

            run cp "${SCRIPT_DIR}/${script}" "$target"
            run chmod +x "$target"
            success "Copied: ${script} -> ${target}"
        done

        # Also copy lib directory
        run cp -r "${SCRIPT_DIR}/lib" "${INSTALL_PREFIX}/lib"
        success "Copied: lib/ -> ${INSTALL_PREFIX}/lib/"

        warn "Note: With the copy method, scripts won't auto-update."
        warn "Re-run this installer after pulling new versions."

        if [[ ":$PATH:" != *":${INSTALL_PREFIX}:"* ]]; then
            echo ""
            warn "${INSTALL_PREFIX} is not in your PATH."
            echo -e "Add this to your shell profile:"
            echo -e "  ${BOLD}export PATH=\"${INSTALL_PREFIX}:\$PATH\"${NC}"
        fi
        ;;

    *)
        die "Unknown install method: ${INSTALL_METHOD}. Use: symlink, alias, or copy"
        ;;
esac

echo ""
header "Installation Complete!"

echo -e "Available commands:"
for item in "${SCRIPTS[@]}"; do
    script="${item%%:*}"
    alias_name="${item#*:}"
    script_name="${script%.sh}"
    case "$INSTALL_METHOD" in
        alias) echo -e "  ${BOLD}git ${alias_name}${NC}" ;;
        *)     echo -e "  ${BOLD}${script_name}${NC}  (or  git ${alias_name}  if aliases installed)" ;;
    esac
done

echo ""
echo -e "Get started:"
echo -e "  ${CYAN}1.${NC} Run ${BOLD}git-setup${NC} (or git setup) for first-time configuration"
echo -e "  ${CYAN}2.${NC} Run ${BOLD}git-start${NC} to create a new branch"
echo -e "  ${CYAN}3.${NC} Run ${BOLD}git-save${NC} to commit changes"
echo -e "  ${CYAN}4.${NC} Run ${BOLD}git-push-pr${NC} to push and create a PR"
echo ""
echo -e "To uninstall: ${BOLD}$(basename "$0") --uninstall${NC}"
echo ""
