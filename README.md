# Git Workflow Scripts

A collection of cross-platform Bash scripts that streamline Git operations and enforce team best practices including branching conventions, conventional commits, and pull request workflows.

## Requirements

- **Git** 2.28+ (for `init.defaultBranch` support)
- **Bash** 4+ (Mac/Linux native, or Git Bash on Windows)
- **GitHub CLI** (`gh`) — for PR creation on GitHub ([install](https://cli.github.com/))
- **GitLab CLI** (`glab`) — for MR creation on GitLab ([install](https://gitlab.com/gitlab-org/cli)) *(optional, use instead of gh for GitLab)*

## Quick Start

```bash
# 1. Clone or download the scripts
git clone <repo-url> git-scripts
cd git-scripts

# 2. Install (choose one method)
./install.sh                          # Symlinks to /usr/local/bin (default)
./install.sh --method alias           # Register as git aliases
./install.sh --method copy --prefix ~/bin  # Copy to ~/bin

# 3. One-time setup
git-setup     # or: git setup

# 4. Start working
git clone <repo URL>
cd <REPO DIRECTORY>


# Option A: Automated workflow (recommended)
git-full "feature/add-login-page"     # Create branch, commit, push, PR

A browser window should open, showing the pool request that has been created for that change.

If you see a button 'Merge pull request', then click on the down arrow next to it and select 'Squash and merge'.
Click on the 'Squash and merge' button.
Click on the 'Confirm squash and merge' button. 

Go back to the terminal window where you are typing the commands.

If you see this, then everything has worked and your change has been successfully merged with the main branch in GIT:
[OK] Cleanup complete!
You are now on: main
[OK] Automated workflow complete!

If not, then type this command and press enter:
git-cleanup

If you see this, then everything has worked and your change has been successfully merged with the main branch in GIT:
✔  Cleanup complete!
You are now on: main

If not, then something has gone wrong. Check the output of the commands you typed to check for any errors and take it from there.

An option would be to start the process from the top and make sure that you follow the instructions precisely.


# Option B: Manual step-by-step
git-start       # Create a feature branch
git-save        # Commit with conventional format
git-sync        # Keep branch up to date
git-push-pr     # Push and create a PR

# 5. After PR is merged
git-cleanup     # Clean up merged branches
```

## Scripts

### `git-create-repo` — Initialize New Project
Quickly initializes a local Git repository and creates a corresponding private repository on GitHub.

- Initializes local Git repository
- Creates an initial `README.md` if it doesn't exist
- Creates a private repository on GitHub using `gh` CLI
- Pushes initial commit to the remote `origin`

```bash
git-create-repo               # Use current directory name as repo name
git-create-repo my-new-proj   # Specify a custom repo name
```

### `git-setup` — Developer Onboarding
One-time setup that configures Git for your team's workflow.

- Configures user name and email
- Sets recommended defaults (rebase on pull, diff3 conflicts, rerere, etc.)
- Generates SSH key if none exists
- Creates a global `.gitignore`
- Configures platform-specific line endings
- Installs useful Git aliases

```bash
git-setup
git-setup --dry-run    # Preview without making changes
```

### `git-start` — Create a Branch
Creates a properly named branch from the latest base branch.

- Enforces naming conventions: `feature/`, `bugfix/`, `hotfix/`, `docs/`, `refactor/`
- Optional ticket ID validation (e.g., `JIRA-123`)
- Auto-fetches latest base branch before branching
- Interactive or command-line mode

```bash
git-start                                          # Interactive
git-start feature/PROJ-123-add-login               # Direct
git-start --type feature --ticket PROJ-123 --desc add-login  # Flags
```

### `git-sync` — Keep Branch Updated
Syncs your current branch with the latest base branch changes.

- Rebases by default (or merge with `--merge`)
- Auto-stashes uncommitted work
- Clear conflict resolution guidance

```bash
git-sync                  # Rebase on base branch
git-sync --merge          # Merge instead of rebase
git-sync --base develop   # Sync with a specific branch
```

### `git-save` — Smart Commit
Stages and commits with conventional commit message enforcement.

- Interactive file staging
- Validates conventional commit format (`feat:`, `fix:`, `docs:`, etc.)
- Shows change summary before committing

```bash
git-save                                    # Interactive
git-save -m "feat: add user login"          # Direct
git-save -a -m "fix: resolve auth bug"      # Stage all + commit
git-save -- src/app.js src/utils.js         # Stage specific files
```

### `git-push-pr` — Push & Create PR
Pushes branch and creates a pull request with auto-generated details.

- Auto-generates PR title from branch name
- Builds PR body from commit log
- Supports GitHub (`gh`) and GitLab (`glab`)
- Sets reviewers from config
- Labels PRs based on branch type
- Optional wait for merge with auto-cleanup

```bash
git-push-pr                                     # Auto-everything
git-push-pr --title "Add login" --draft         # Custom title, draft
git-push-pr --reviewer @johndoe --open          # Add reviewer, open in browser
git-push-pr --wait                              # Wait for merge, then cleanup
```

### `git-full` — Complete Automated Workflow
Combines `git-start`, `git-save`, and `git-push-pr` into a single command.

- Creates a new branch from the base branch
- Stages all changes and commits with message from branch name
- Pushes to remote and creates a pull request
- Optional: waits for PR merge and runs cleanup automatically
- **Note:** If not using `--wait`, run `git-cleanup` after the PR is merged

```bash
git-full "feature/add-login-page"              # Full automation
git-full "bugfix/fix login issue"              # Spaces converted to dashes
git-full "feature/PROJ-123-auth" --wait        # Wait for merge + cleanup
git-full "feature/new-page" --base develop     # Specify base branch
```

### `git-cleanup` — Post-Merge Cleanup
Cleans up after a branch has been merged.

- Switches to base branch and pulls latest
- Deletes merged local branch
- Optionally deletes remote branch
- Prunes stale remote-tracking branches
- Batch mode for all merged branches

```bash
git-cleanup              # Clean current branch
git-cleanup --all        # Clean ALL merged branches
git-cleanup --prune-only # Just prune remote-tracking branches
```

### `git-status-report` — Quick Overview
Displays a comprehensive view of your Git repository state.

- Branch info with ahead/behind counts
- Working tree status (staged, modified, untracked)
- Recent commits on your branch
- Open PRs (with `--prs` flag)
- Contextual action suggestions

```bash
git-status-report                  # Basic report
git-status-report --prs            # Include open PRs
git-status-report --all-branches   # Show all local branches
```

### `git-hotfix` — Emergency Production Fix
Guided workflow for urgent production fixes.

- Creates hotfix branch directly from base branch
- Walks through fix, commit, push, PR in one flow
- Marks PR as critical/high-priority
- Optional release tagging

```bash
git-hotfix                                          # Interactive
git-hotfix --ticket PROJ-456 --desc fix-auth-crash  # Direct
git-hotfix --tag v1.2.1                             # With release tag
```

## Configuration

Create a `.git-workflow.conf` file in your repo root, home directory, or alongside the scripts:

```ini
# Base branch (leave empty to auto-detect main/master)
BASE_BRANCH=main

# Allowed branch prefixes
BRANCH_PREFIXES=feature,bugfix,hotfix,docs,refactor

# Conventional commit prefixes
COMMIT_PREFIXES=feat,fix,docs,refactor,test,chore,style,perf,ci,build,revert

# PR platform: github | gitlab | bitbucket
PR_PLATFORM=github

# Default PR reviewers
DEFAULT_REVIEWERS=@team-leads

# Require ticket IDs in branch names
REQUIRE_TICKET_ID=false

# Ticket ID pattern (regex)
TICKET_PATTERN=[A-Z]+-[0-9]+
```

**Config file search order:** repo root > home directory > script directory

## Common Flags

All scripts support these flags:

| Flag | Description |
|------|-------------|
| `--dry-run` | Preview actions without making changes |
| `--verbose` | Show detailed command output |
| `--help`, `-h` | Show help for the script |

## Branching Strategy

These scripts enforce **GitHub Flow**:

1. `main` is always deployable
2. Create feature branches from `main`
3. Use descriptive branch names with prefixes
4. Push early, open PR when ready
5. Merge via PR only (no direct pushes to `main`)

```
main ─────────────────────────────────────────────
  │                          ▲
  └── feature/PROJ-123-... ──┘  (PR + merge)
  │                          ▲
  └── bugfix/PROJ-456-... ───┘  (PR + merge)
  │                   ▲
  └── hotfix/fix-... ─┘  (PR + merge, fast)
```

## Platform Support

| Platform | Shell | Notes |
|----------|-------|-------|
| macOS | Terminal, iTerm2 | Native Bash or Zsh |
| Linux | Any terminal | Native Bash |
| Windows | Git Bash | Bundled with Git for Windows |
| Windows | WSL | Full Linux compatibility |

## Uninstalling

```bash
./install.sh --uninstall
```

## Project Structure

```
git-scripts/
├── git-create-repo.sh     # Initialize new projects
├── git-setup.sh           # Developer onboarding
├── git-start.sh           # Create branches
├── git-sync.sh            # Sync with base branch
├── git-save.sh            # Smart commits
├── git-push-pr.sh         # Push and create PRs
├── git-cleanup.sh         # Post-merge cleanup
├── git-status-report.sh   # Repository overview
├── git-hotfix.sh          # Emergency hotfix workflow
├── git-full.sh            # Complete automated workflow
├── git-finish.sh          # Sync and cleanup combined
├── git-switch.sh          # Smart branch switching
├── lib/
│   ├── common.sh          # Shared functions (colors, logging, validation)
│   ├── platform.sh        # OS detection and platform-specific behavior
│   └── config.sh          # Configuration file parser
├── .git-workflow.conf     # Default configuration
├── install.sh             # Installer / uninstaller
└── README.md              # This file
```
