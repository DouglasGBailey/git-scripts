# Git Workflow Scripts - Proposal

## Cross-Platform Strategy

- **Bash scripts** (`.sh`) for Mac/Linux
- **Same scripts work on Windows** via Git Bash (bundled with Git for Windows) - no need for separate `.bat`/`.ps1` files
- Add a shebang (`#!/usr/bin/env bash`) and keep to POSIX-compatible constructs where possible
- Use `git config` for company defaults so scripts stay thin

## Proposed Scripts

### 1. `git-setup.sh` - One-time developer onboarding
- Configure user name/email from prompts
- Set recommended global config (default branch `main`, pull rebase, merge conflict style)
- Set up SSH key if not present
- Configure `.gitignore` global defaults
- Set push default to `current`

### 2. `git-start.sh` - Start a new feature/bugfix/hotfix branch
- Enforces branch naming convention: `feature/`, `bugfix/`, `hotfix/` + ticket ID + short description
- Example: `feature/JIRA-123-add-login-page`
- Auto-fetches latest `main`/`develop` before branching
- Validates branch name format before creating

### 3. `git-sync.sh` - Keep your branch up to date
- Fetches latest from remote
- Rebases current branch on top of `main` (or configurable base branch)
- Handles stashing uncommitted work automatically
- Warns on conflicts and provides resolution guidance

### 4. `git-save.sh` - Smart commit helper
- Stages changes interactively or all
- Enforces conventional commit messages (e.g., `feat:`, `fix:`, `docs:`, `refactor:`)
- Validates message format before committing
- Optionally runs pre-commit hooks (lint, format)

### 5. `git-push-pr.sh` - Push and create pull request
- Pushes current branch to remote
- Creates PR via GitHub CLI (`gh`) / GitLab CLI (`glab`) / Bitbucket API
- Auto-fills PR template with branch name, commit log, and ticket link
- Sets reviewers from a team config file
- Labels PR based on branch prefix (feature/bugfix/hotfix)

### 6. `git-cleanup.sh` - Post-merge cleanup
- Switches back to `main`
- Pulls latest
- Deletes the merged local branch
- Prunes stale remote tracking branches

### 7. `git-status-report.sh` - Quick overview
- Shows current branch, ahead/behind status
- Lists uncommitted changes
- Shows recent commits on branch
- Displays open PRs for current user

### 8. `git-hotfix.sh` - Emergency production fix workflow
- Creates hotfix branch from `main` (not `develop`)
- Guides through fix, commit, push, PR in one flow
- Tags the release after merge

## Configuration

### `.git-workflow.conf` - Per-repo config file
```
BASE_BRANCH=main
BRANCH_PREFIXES=feature,bugfix,hotfix,docs,refactor
COMMIT_PREFIXES=feat,fix,docs,refactor,test,chore
PR_PLATFORM=github          # github | gitlab | bitbucket
DEFAULT_REVIEWERS=@team-leads
REQUIRE_TICKET_ID=true
TICKET_PATTERN=[A-Z]+-[0-9]+
```

## Project Structure

```
git-scripts/
├── git-setup.sh
├── git-start.sh
├── git-sync.sh
├── git-save.sh
├── git-push-pr.sh
├── git-cleanup.sh
├── git-status-report.sh
├── git-hotfix.sh
├── lib/
│   ├── common.sh          # Shared functions (colors, logging, validation)
│   ├── platform.sh         # OS detection and platform-specific behavior
│   └── config.sh           # Config file parser
├── .git-workflow.conf      # Default config template
├── install.sh              # Adds scripts to PATH or creates git aliases
└── README.md
```

## Key Design Decisions

- **Git aliases integration**: `install.sh` registers scripts as `git start`, `git sync`, etc. via `git config --global alias`
- **Colored output** with fallback for non-TTY environments
- **Dry-run mode** (`--dry-run`) on every script so users can preview actions
- **Verbose mode** (`--verbose`) for debugging
- **No destructive defaults** - force-push and hard resets always require explicit flags
- **Platform detection** in `lib/platform.sh` to handle path separators, line endings, and tool availability

## Dependencies

- Git 2.28+ (for `init.defaultBranch`)
- `gh` CLI (for GitHub PR creation) - or equivalent for GitLab/Bitbucket
- Bash 4+ (Git Bash on Windows ships with this)

## Branching Strategy Enforced

The scripts would encode a **GitHub Flow** (or optionally **Git Flow**) pattern:
1. `main` is always deployable
2. Branch off `main` for all work
3. Use descriptive branch names with prefixes
4. Push early and often
5. Open PR when ready for review
6. Merge via PR only (no direct pushes to `main`)
