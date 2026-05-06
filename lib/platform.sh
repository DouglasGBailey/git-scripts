#!/usr/bin/env bash
# ==============================================================================
# platform.sh - OS detection and platform-specific behavior
# ==============================================================================

[[ -n "${_GIT_WORKFLOW_PLATFORM_LOADED:-}" ]] && return 0
_GIT_WORKFLOW_PLATFORM_LOADED=1

# ------------------------------------------------------------------------------
# OS Detection
# ------------------------------------------------------------------------------
detect_os() {
    case "$(uname -s)" in
        Linux*)   echo "linux"   ;;
        Darwin*)  echo "macos"   ;;
        CYGWIN*)  echo "windows" ;;
        MINGW*)   echo "windows" ;;  # Git Bash on Windows
        MSYS*)    echo "windows" ;;
        *)        echo "unknown" ;;
    esac
}

PLATFORM="$(detect_os)"

# ------------------------------------------------------------------------------
# Platform-specific path handling
# ------------------------------------------------------------------------------

# Convert a path to the native format for the current OS
native_path() {
    local path="$1"
    if [[ "$PLATFORM" == "windows" ]]; then
        # Convert /c/Users/... to C:\Users\... for Windows-native tools
        echo "$path" | sed 's|^/\([a-zA-Z]\)/|\1:\\|' | sed 's|/|\\|g'
    else
        echo "$path"
    fi
}

# Get the user's home directory reliably across platforms
get_home_dir() {
    if [[ -n "${HOME:-}" ]]; then
        echo "$HOME"
    elif [[ "$PLATFORM" == "windows" && -n "${USERPROFILE:-}" ]]; then
        echo "$USERPROFILE"
    else
        echo ~
    fi
}

# ------------------------------------------------------------------------------
# Tool availability checks
# ------------------------------------------------------------------------------

# Check if a command is available
has_command() {
    command -v "$1" &>/dev/null
}

# Check for GitHub CLI
has_gh_cli() {
    has_command gh
}

# Install GitHub CLI
install_gh() {
    if has_gh_cli; then
        return 0
    fi

    info "GitHub CLI (gh) is not installed. Attempting to install..."

    case "$PLATFORM" in
        macos)
            if has_command brew; then
                run brew install gh
            else
                die "Homebrew is not installed. Please install Homebrew or manually install GitHub CLI: https://cli.github.com/"
            fi
            ;;
        linux)
            if has_command apt-get; then
                info "Using apt-get to install gh..."
                run "curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg"
                run "sudo chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg"
                run "echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null"
                run "sudo apt-get update"
                run "sudo apt-get install gh -y"
            elif has_command dnf; then
                info "Using dnf to install gh..."
                run "sudo dnf config-manager --add-repo https://cli.github.com/packages/rpm/gh-cli.repo"
                run "sudo dnf install gh -y"
            elif has_command pacman; then
                info "Using pacman to install gh..."
                run "sudo pacman -S github-cli --noconfirm"
            else
                die "Unsupported Linux distribution. Please manually install GitHub CLI: https://cli.github.com/"
            fi
            ;;
        windows)
            if has_command winget; then
                run winget install --id GitHub.cli
            elif has_command choco; then
                run choco install gh
            elif has_command scoop; then
                run scoop install gh
            else
                die "No supported Windows package manager found (winget, choco, scoop). Please manually install GitHub CLI: https://cli.github.com/"
            fi
            ;;
        *)
            die "Cannot automatically install gh on this platform ($PLATFORM). Please install it manually: https://cli.github.com/"
            ;;
    esac

    if has_gh_cli || $DRY_RUN; then
        success "GitHub CLI (gh) installed successfully (or dry-run)."
    else
        die "Failed to install GitHub CLI. Please install it manually: https://cli.github.com/"
    fi
}

# Check for GitLab CLI
has_glab_cli() {
    has_command glab
}

# Determine which PR platform CLI is available
detect_pr_tool() {
    if has_gh_cli; then
        echo "gh"
    elif has_glab_cli; then
        echo "glab"
    else
        echo "none"
    fi
}

# Get the git version as a comparable string
git_version() {
    git --version | sed 's/git version //' | cut -d' ' -f1
}

# Check if git version is at least the specified version
git_version_at_least() {
    local required="$1"
    local current
    current="$(git_version)"

    # Compare version strings using sort -V
    printf '%s\n%s\n' "$required" "$current" | sort -V | head -n1 | grep -q "^${required}$"
}

# ------------------------------------------------------------------------------
# Clipboard support (cross-platform)
# ------------------------------------------------------------------------------
copy_to_clipboard() {
    local text="$1"
    case "$PLATFORM" in
        macos)   echo -n "$text" | pbcopy   ;;
        linux)
            if has_command xclip; then
                echo -n "$text" | xclip -selection clipboard
            elif has_command xsel; then
                echo -n "$text" | xsel --clipboard --input
            elif has_command wl-copy; then
                echo -n "$text" | wl-copy
            else
                return 1
            fi
            ;;
        windows) echo -n "$text" | clip     ;;
        *)       return 1                    ;;
    esac
}

# ------------------------------------------------------------------------------
# Open URL in default browser (cross-platform)
# ------------------------------------------------------------------------------
open_url() {
    local url="$1"
    case "$PLATFORM" in
        macos)   open "$url"          ;;
        linux)   xdg-open "$url" 2>/dev/null || echo "Open: $url" ;;
        windows) start "$url"         ;;
        *)       echo "Open: $url"    ;;
    esac
}

# ------------------------------------------------------------------------------
# Line ending handling
# ------------------------------------------------------------------------------
configure_line_endings() {
    case "$PLATFORM" in
        windows)
            # On Windows, convert CRLF to LF on commit, LF to CRLF on checkout
            git config --global core.autocrlf true
            ;;
        *)
            # On Mac/Linux, only convert CRLF to LF on commit
            git config --global core.autocrlf input
            ;;
    esac
}

# ------------------------------------------------------------------------------
# SSH key path
# ------------------------------------------------------------------------------
get_ssh_dir() {
    echo "$(get_home_dir)/.ssh"
}

get_default_ssh_key() {
    local ssh_dir
    ssh_dir="$(get_ssh_dir)"

    # Check for common key types in preference order
    for key in ed25519 ecdsa rsa; do
        if [[ -f "${ssh_dir}/id_${key}" ]]; then
            echo "${ssh_dir}/id_${key}"
            return 0
        fi
    done
    return 1
}
