#!/usr/bin/env bash
# ==============================================================================
# git-setup.sh - One-time developer onboarding for Git
# ==============================================================================
# Sets up Git configuration, SSH keys, global .gitignore, and recommended
# defaults for a smooth team workflow.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
source "${SCRIPT_DIR}/lib/platform.sh"
source "${SCRIPT_DIR}/lib/config.sh"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

One-time developer onboarding — configures Git for your team's workflow.

Options:
  --dry-run     Show what would be done without making changes
  --verbose     Show detailed output
  --help, -h    Show this help message

What it does:
  1. Configures user name and email
  2. Sets recommended Git global defaults
  3. Generates SSH key if none exists
  4. Creates a global .gitignore
  5. Configures platform-specific line endings
EOF
}

parse_common_flags "$@"

header "Git Developer Setup"

echo -e "Platform detected: ${BOLD}${PLATFORM}${NC}"
echo -e "Git version: ${BOLD}$(git_version)${NC}"
echo ""

# --------------------------------------------------------------------------
# 1. User identity
# --------------------------------------------------------------------------
header "Step 1: User Identity"

current_name="$(git config --global user.name 2>/dev/null || echo "")"
current_email="$(git config --global user.email 2>/dev/null || echo "")"

if [[ -n "$current_name" ]]; then
    info "Current name: ${current_name}"
fi
if [[ -n "$current_email" ]]; then
    info "Current email: ${current_email}"
fi

new_name="$(prompt_with_default "Your full name" "${current_name:-John Doe}")"
new_email="$(prompt_with_default "Your email address" "${current_email:-you@company.com}")"

run git config --global user.name "$new_name"
run git config --global user.email "$new_email"
success "Identity set: ${new_name} <${new_email}>"

# --------------------------------------------------------------------------
# 2. Recommended global defaults
# --------------------------------------------------------------------------
header "Step 2: Git Global Defaults"

# Default branch name
run git config --global init.defaultBranch main
success "Default branch: main"

# Pull strategy — rebase to keep history clean
run git config --global pull.rebase true
success "Pull strategy: rebase"

# Push default — push current branch only
run git config --global push.default current
success "Push default: current branch"

# Auto-setup remote tracking
run git config --global push.autoSetupRemote true
success "Auto-setup remote tracking: enabled"

# Merge conflict style — shows common ancestor for easier resolution
run git config --global merge.conflictstyle diff3
success "Merge conflict style: diff3 (shows common ancestor)"

# Enable rerere — remember conflict resolutions
run git config --global rerere.enabled true
success "Rerere (reuse recorded resolution): enabled"

# Better diff algorithm
run git config --global diff.algorithm histogram
success "Diff algorithm: histogram"

# Color output
run git config --global color.ui auto
success "Color output: auto"

# Credential caching
case "$PLATFORM" in
    macos)
        run git config --global credential.helper osxkeychain
        success "Credential helper: macOS Keychain"
        ;;
    linux)
        run git config --global credential.helper "cache --timeout=3600"
        success "Credential helper: cache (1 hour)"
        ;;
    windows)
        run git config --global credential.helper manager
        success "Credential helper: Windows Credential Manager"
        ;;
esac

# --------------------------------------------------------------------------
# 3. Line endings
# --------------------------------------------------------------------------
header "Step 3: Line Endings"

configure_line_endings
success "Line endings configured for ${PLATFORM}"

# --------------------------------------------------------------------------
# 4. Global .gitignore
# --------------------------------------------------------------------------
header "Step 4: Global .gitignore"

GLOBAL_GITIGNORE="$(get_home_dir)/.gitignore_global"

if [[ -f "$GLOBAL_GITIGNORE" ]]; then
    info "Global .gitignore already exists at: ${GLOBAL_GITIGNORE}"
    if confirm "Overwrite with recommended defaults?"; then
        WRITE_GITIGNORE=true
    else
        WRITE_GITIGNORE=false
    fi
else
    WRITE_GITIGNORE=true
fi

if $WRITE_GITIGNORE; then
    if ! $DRY_RUN; then
        cat > "$GLOBAL_GITIGNORE" <<'GITIGNORE'
# ==============================================================================
# Global .gitignore - OS and editor generated files
# ==============================================================================

# macOS
.DS_Store
.AppleDouble
.LSOverride
._*
.Spotlight-V100
.Trashes

# Windows
Thumbs.db
ehthumbs.db
Desktop.ini
$RECYCLE.BIN/

# Linux
*~
.directory

# Editors
*.swp
*.swo
*~
.idea/
.vscode/
*.sublime-project
*.sublime-workspace
*.code-workspace

# Environment files
.env
.env.local
.env.*.local

# Node
node_modules/
npm-debug.log*
yarn-debug.log*
yarn-error.log*

# Python
__pycache__/
*.py[cod]
*.pyo
.venv/
venv/
*.egg-info/

# Build outputs
dist/
build/
*.log
GITIGNORE
    fi
    run git config --global core.excludesfile "$GLOBAL_GITIGNORE"
    success "Global .gitignore created at: ${GLOBAL_GITIGNORE}"
else
    info "Skipped global .gitignore update"
fi

# --------------------------------------------------------------------------
# 5. SSH key
# --------------------------------------------------------------------------
header "Step 5: SSH Key"

SSH_DIR="$(get_ssh_dir)"
existing_key="$(get_default_ssh_key 2>/dev/null || echo "")"

if [[ -n "$existing_key" ]]; then
    info "SSH key already exists: ${existing_key}"
    info "Public key:"
    echo ""
    if ! $DRY_RUN; then
        cat "${existing_key}.pub"
    fi
    echo ""
else
    info "No SSH key found."
    if confirm "Generate a new ED25519 SSH key?"; then
        if ! $DRY_RUN; then
            mkdir -p "$SSH_DIR"
            chmod 700 "$SSH_DIR"
            ssh-keygen -t ed25519 -C "$new_email" -f "${SSH_DIR}/id_ed25519" -N ""
        else
            echo -e "${DIM}[DRY-RUN] ssh-keygen -t ed25519 -C \"$new_email\" -f \"${SSH_DIR}/id_ed25519\"${NC}"
        fi
        success "SSH key generated: ${SSH_DIR}/id_ed25519"
        echo ""
        info "Public key (add this to GitHub/GitLab):"
        echo ""
        if ! $DRY_RUN; then
            cat "${SSH_DIR}/id_ed25519.pub"
        fi
        echo ""

        # Start ssh-agent and add key
        if ! $DRY_RUN; then
            eval "$(ssh-agent -s)" &>/dev/null
            ssh-add "${SSH_DIR}/id_ed25519" 2>/dev/null
        fi
        success "Key added to SSH agent"
    else
        info "Skipped SSH key generation"
    fi
fi

# --------------------------------------------------------------------------
# 6. Useful Git aliases
# --------------------------------------------------------------------------
header "Step 6: Git Aliases"

if confirm "Install recommended Git aliases?"; then
    run git config --global alias.st status
    run git config --global alias.co checkout
    run git config --global alias.br branch
    run git config --global alias.ci commit
    run git config --global alias.unstage "reset HEAD --"
    run git config --global alias.last "log -1 HEAD"
    run git config --global alias.lg "log --oneline --graph --decorate --all -20"
    run git config --global alias.branches "branch -a --sort=-committerdate"
    run git config --global alias.stashes "stash list"
    run git config --global alias.amend "commit --amend --no-edit"
    success "Git aliases installed"
else
    info "Skipped alias installation"
fi

# --------------------------------------------------------------------------
# Done
# --------------------------------------------------------------------------
header "Setup Complete!"

echo -e "Your Git environment is configured and ready to go."
echo ""
echo -e "Next steps:"
echo -e "  ${CYAN}1.${NC} Add your SSH public key to GitHub/GitLab"
echo -e "  ${CYAN}2.${NC} Install the GitHub CLI: ${BOLD}brew install gh${NC} (or equivalent)"
echo -e "  ${CYAN}3.${NC} Run ${BOLD}git-start.sh${NC} to create your first feature branch"
echo ""
