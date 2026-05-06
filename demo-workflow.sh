#!/usr/bin/env bash
# ==============================================================================
# demo-workflow.sh — End-to-end demo & test harness for git-workflow scripts
# ==============================================================================
# Accepts a GitHub repository URL, clones it, and builds a multi-directory
# website step-by-step using every git-workflow script. Serves as both a
# teaching walkthrough and an automated test suite.
#
# Usage:
#   ./demo-workflow.sh <github-repo-url> [OPTIONS]
#
# The target repo should be EMPTY (newly created on GitHub).
# ==============================================================================

set -uo pipefail

# ==============================================================================
# Globals
# ==============================================================================
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR=""
REPO_URL=""
OWNER_REPO=""
INTERACTIVE=false
KEEP_DIR=false
SKIP_MERGE=false

# Test tracking
PASS=0
FAIL=0
TOTAL=0
TEST_LOG=()

# ==============================================================================
# Colors (auto-disabled when not a TTY)
# ==============================================================================
if [[ -t 1 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    MAGENTA='\033[0;35m'
    BOLD='\033[1m'
    DIM='\033[2m'
    NC='\033[0m'
else
    RED='' GREEN='' YELLOW='' BLUE='' CYAN='' MAGENTA='' BOLD='' DIM='' NC=''
fi

# ==============================================================================
# Logging helpers
# ==============================================================================
info()    { echo -e "${BLUE}  [INFO]${NC} $*"; }
ok()      { echo -e "${GREEN}  [OK]${NC} $*"; }
warn()    { echo -e "${YELLOW}  [WARN]${NC} $*" >&2; }
fail_msg(){ echo -e "${RED}  [FAIL]${NC} $*" >&2; }

phase_header() {
    local num="$1"
    local title="$2"
    echo ""
    echo -e "${BOLD}${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BOLD}${MAGENTA}  PHASE ${num}: ${title}${NC}"
    echo -e "${BOLD}${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

step_header() {
    echo ""
    echo -e "${CYAN}  ── $* ──${NC}"
    echo ""
}

teaching_note() {
    echo -e "${DIM}  📖 $*${NC}"
}

# ==============================================================================
# Test assertion helpers
# ==============================================================================
assert() {
    local description="$1"
    local result="$2"  # "pass" or "fail"
    local detail="${3:-}"

    ((TOTAL++))
    if [[ "$result" == "pass" ]]; then
        ((PASS++))
        echo -e "  ${GREEN}✓ PASS${NC} — ${description}"
        TEST_LOG+=("PASS: ${description}")
    else
        ((FAIL++))
        echo -e "  ${RED}✗ FAIL${NC} — ${description}"
        if [[ -n "$detail" ]]; then
            echo -e "         ${DIM}${detail}${NC}"
        fi
        TEST_LOG+=("FAIL: ${description} ${detail}")
    fi
}

assert_eq() {
    local description="$1"
    local expected="$2"
    local actual="$3"

    if [[ "$expected" == "$actual" ]]; then
        assert "$description" "pass"
    else
        assert "$description" "fail" "expected='${expected}' actual='${actual}'"
    fi
}

assert_contains() {
    local description="$1"
    local haystack="$2"
    local needle="$3"

    if echo "$haystack" | grep -q "$needle" 2>/dev/null; then
        assert "$description" "pass"
    else
        assert "$description" "fail" "output does not contain '${needle}'"
    fi
}

assert_exit_code() {
    local description="$1"
    local code="$2"

    if [[ "$code" -eq 0 ]]; then
        assert "$description" "pass"
    else
        assert "$description" "fail" "exit code=${code}"
    fi
}

assert_branch() {
    local expected="$1"
    local actual
    actual="$(git symbolic-ref --short HEAD 2>/dev/null || echo "")"
    assert_eq "Current branch is '${expected}'" "$expected" "$actual"
}

assert_branch_deleted() {
    local branch="$1"
    if git show-ref --verify --quiet "refs/heads/${branch}" 2>/dev/null; then
        assert "Branch '${branch}' is deleted locally" "fail" "branch still exists"
    else
        assert "Branch '${branch}' is deleted locally" "pass"
    fi
}

assert_clean_tree() {
    if git diff --quiet --exit-code 2>/dev/null && git diff --cached --quiet --exit-code 2>/dev/null; then
        assert "Working tree is clean" "pass"
    else
        assert "Working tree is clean" "fail" "uncommitted changes exist"
    fi
}

assert_file_exists() {
    local file="$1"
    if [[ -f "$file" ]]; then
        assert "File '${file}' exists" "pass"
    else
        assert "File '${file}' exists" "fail"
    fi
}

# ==============================================================================
# Interactive pause
# ==============================================================================
pause_if_interactive() {
    if $INTERACTIVE; then
        echo ""
        read -rp "$(echo -e "${YELLOW}  Press Enter to continue to the next phase...${NC}")"
    fi
}

# ==============================================================================
# Merge helper — merges the current branch's PR on GitHub
# ==============================================================================
merge_current_pr() {
    local branch="$1"

    if $SKIP_MERGE; then
        info "Skipping merge (--skip-merge mode)"
        return 0
    fi

    info "Merging PR for '${branch}' via GitHub CLI..."
    # Small delay to let GitHub process the PR
    sleep 2

    local merge_output
    merge_output=$(gh pr merge "$branch" --merge --delete-branch 2>&1) || {
        warn "gh pr merge failed, retrying in 5s..."
        sleep 5
        merge_output=$(gh pr merge "$branch" --merge --delete-branch 2>&1) || {
            fail_msg "Could not merge PR: ${merge_output}"
            return 1
        }
    }
    ok "PR merged successfully"

    # Verify merge via API
    local pr_state
    pr_state=$(gh pr view "$branch" --json state -q .state 2>/dev/null || echo "UNKNOWN")
    assert "PR for '${branch}' is merged" "$(if [[ "$pr_state" == "MERGED" ]]; then echo pass; else echo fail; fi)"
}

# ==============================================================================
# Usage / help
# ==============================================================================
show_help() {
    cat <<EOF
Usage: $(basename "$0") <github-repo-url> [OPTIONS]

End-to-end demo and test harness for git-workflow scripts.

Clones the given GitHub repository, then builds a multi-directory website
step by step, exercising every git-workflow script along the way.

Arguments:
  github-repo-url    URL of an EMPTY GitHub repository
                     (e.g., https://github.com/you/demo-repo)

Options:
  -i, --interactive  Pause between phases (for teaching / live demos)
  --keep             Keep the working directory after completion
  --skip-merge       Create PRs but don't merge them
  --help, -h         Show this help message

Prerequisites:
  - git 2.28+
  - GitHub CLI (gh) authenticated
  - The git-workflow scripts in the same directory as this script

Example:
  # Create a new empty repo on GitHub, then:
  $(basename "$0") https://github.com/yourname/workflow-demo

  # Interactive teaching mode:
  $(basename "$0") https://github.com/yourname/workflow-demo -i

  # Keep working directory for inspection:
  $(basename "$0") https://github.com/yourname/workflow-demo --keep
EOF
}

# ==============================================================================
# Argument parsing
# ==============================================================================
parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)        show_help; exit 0 ;;
            -i|--interactive) INTERACTIVE=true; shift ;;
            --keep)           KEEP_DIR=true; shift ;;
            --skip-merge)     SKIP_MERGE=true; shift ;;
            -*)               echo "Unknown option: $1"; show_help; exit 1 ;;
            *)
                if [[ -z "$REPO_URL" ]]; then
                    REPO_URL="$1"
                else
                    echo "Unexpected argument: $1"; exit 1
                fi
                shift
                ;;
        esac
    done

    if [[ -z "$REPO_URL" ]]; then
        echo -e "${RED}Error: GitHub repository URL is required.${NC}"
        echo ""
        show_help
        exit 1
    fi
}

# ==============================================================================
# PHASE 0: Prerequisites
# ==============================================================================
phase_0_prerequisites() {
    phase_header 0 "Prerequisites Check"

    teaching_note "Before using the workflow scripts, you need git, bash, and the GitHub CLI."

    # Check git
    if command -v git &>/dev/null; then
        local git_ver
        git_ver=$(git --version | sed 's/git version //')
        ok "git found: ${git_ver}"
    else
        fail_msg "git is not installed"
        exit 1
    fi

    # Check gh CLI
    if command -v gh &>/dev/null; then
        ok "GitHub CLI (gh) found"
    else
        fail_msg "GitHub CLI (gh) not found. Install: https://cli.github.com/"
        exit 1
    fi

    # Check gh auth
    if gh auth status &>/dev/null 2>&1; then
        ok "GitHub CLI is authenticated"
    else
        fail_msg "GitHub CLI not authenticated. Run: gh auth login"
        exit 1
    fi

    # Check scripts exist
    local missing=0
    for script in git-start.sh git-save.sh git-sync.sh git-push-pr.sh git-cleanup.sh git-status-report.sh git-hotfix.sh; do
        if [[ ! -f "${SCRIPTS_DIR}/${script}" ]]; then
            fail_msg "Missing script: ${script}"
            ((missing++))
        fi
    done
    if [[ $missing -eq 0 ]]; then
        ok "All workflow scripts found in ${SCRIPTS_DIR}"
    else
        exit 1
    fi

    # Check scripts are executable
    chmod +x "${SCRIPTS_DIR}"/*.sh "${SCRIPTS_DIR}"/lib/*.sh 2>/dev/null
    ok "Scripts are executable"

    echo ""
    ok "All prerequisites satisfied"
}

# ==============================================================================
# PHASE 1: Clone & Initial Commit
# ==============================================================================
phase_1_clone_and_init() {
    phase_header 1 "Clone Repository & Initial Commit"

    teaching_note "Every project starts with cloning the repo and making an initial commit."
    teaching_note "We'll add a README.md and the .git-workflow.conf configuration file."

    # Create temporary working directory
    WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/git-workflow-demo.XXXXXX")
    info "Working directory: ${WORK_DIR}"

    # Clone the repo
    step_header "Cloning repository"
    info "Running: git clone ${REPO_URL} ${WORK_DIR}/repo"

    if ! git clone "$REPO_URL" "${WORK_DIR}/repo" 2>&1; then
        fail_msg "Failed to clone repository"
        exit 1
    fi
    ok "Repository cloned"

    cd "${WORK_DIR}/repo"

    # Extract owner/repo for API calls later
    OWNER_REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || echo "")
    if [[ -z "$OWNER_REPO" ]]; then
        # Try extracting from URL
        OWNER_REPO=$(echo "$REPO_URL" | sed 's|.*github\.com[:/]\(.*\)\.git$|\1|; s|.*github\.com[:/]\(.*\)$|\1|')
    fi
    info "Repository: ${OWNER_REPO}"

    # Check if repo is empty
    if git rev-parse HEAD &>/dev/null 2>&1; then
        warn "Repository is not empty. The demo works best with an empty repo."
        warn "Continuing anyway — existing content will be preserved."
    else
        info "Empty repository detected — initializing."
    fi

    # Create initial files
    step_header "Creating initial files"

    teaching_note "We create a README.md and .git-workflow.conf to establish the project."

    cat > README.md <<'EOF'
# Demo Website

A sample multi-directory website built using the **git-workflow scripts**.

This repository was created automatically by `demo-workflow.sh` to demonstrate
the full Git workflow including branching, conventional commits, pull requests,
syncing, and cleanup.

## Structure

```
├── index.html          - Main landing page
├── css/styles.css      - Stylesheet
├── js/main.js          - JavaScript
└── pages/
    ├── about.html      - About page
    └── contact.html    - Contact page
```
EOF

    cat > .git-workflow.conf <<'EOF'
BASE_BRANCH=main
BRANCH_PREFIXES=feature,bugfix,hotfix,docs,refactor
COMMIT_PREFIXES=feat,fix,docs,refactor,test,chore,style,perf,ci,build,revert
PR_PLATFORM=github
DEFAULT_REVIEWERS=
REQUIRE_TICKET_ID=false
TICKET_PATTERN=[A-Z]+-[0-9]+
EOF

    assert_file_exists "README.md"
    assert_file_exists ".git-workflow.conf"

    # Initial commit using git-save
    step_header "Testing: git-save (initial commit)"

    teaching_note "git-save stages your changes and commits with a conventional message."
    teaching_note "Running: git-save -a -m 'feat: initialise project with README and config'"

    local save_output
    save_output=$("${SCRIPTS_DIR}/git-save.sh" -a -m "feat: initialise project with README and config" 2>&1)
    local save_code=$?

    echo "$save_output"
    assert_exit_code "git-save exits successfully" "$save_code"
    assert_clean_tree

    local last_msg
    last_msg=$(git log -1 --format="%s" 2>/dev/null)
    assert_eq "Commit message is correct" "feat: initialise project with README and config" "$last_msg"

    # Push initial commit to main
    info "Pushing initial commit to main..."
    git push -u origin main 2>&1 || git push -u origin HEAD:main 2>&1
    ok "Initial commit pushed"

    # Create labels for PR auto-labeling
    step_header "Creating GitHub labels"
    gh label create enhancement --description "New feature" --color 0E8A16 2>/dev/null || true
    gh label create bug --description "Bug fix" --color D93F0B 2>/dev/null || true
    gh label create critical --description "Critical fix" --color B60205 2>/dev/null || true
    gh label create documentation --description "Documentation" --color 0075CA 2>/dev/null || true
    ok "Labels created"

    pause_if_interactive
}

# ==============================================================================
# PHASE 2: Feature — HTML Base Structure
# ==============================================================================
phase_2_html_structure() {
    phase_header 2 "Feature: HTML Base Structure"

    teaching_note "The first feature adds the landing page and CSS stylesheet."
    teaching_note "Workflow: git-start → write code → git-save → git-push-pr → merge → git-cleanup"

    local BRANCH="feature/add-html-structure"

    # --- git-start ---
    step_header "Testing: git-start"
    teaching_note "Running: git-start ${BRANCH}"

    local start_output
    start_output=$(echo "y" | "${SCRIPTS_DIR}/git-start.sh" "$BRANCH" 2>&1)
    local start_code=$?

    echo "$start_output"
    assert_exit_code "git-start exits successfully" "$start_code"
    assert_branch "$BRANCH"

    # --- Create website files ---
    step_header "Creating website files"

    mkdir -p css

    cat > index.html <<'HTMLEOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Demo Website</title>
    <link rel="stylesheet" href="css/styles.css">
</head>
<body>
    <nav class="navbar">
        <div class="nav-brand">Demo Site</div>
        <ul class="nav-links">
            <li><a href="index.html" class="active">Home</a></li>
            <li><a href="pages/about.html">About</a></li>
            <li><a href="pages/contact.html">Contact</a></li>
        </ul>
    </nav>

    <main class="container">
        <section class="hero">
            <h1>Welcome to the Demo Website</h1>
            <p>This site was built using git-workflow scripts to demonstrate
               branching, conventional commits, and pull requests.</p>
        </section>
    </main>

    <footer class="footer">
        <p>&copy; 2025 Demo Website. Built with git-workflow scripts.</p>
    </footer>
</body>
</html>
HTMLEOF

    cat > css/styles.css <<'CSSEOF'
/* Base reset and typography */
*, *::before, *::after {
    margin: 0;
    padding: 0;
    box-sizing: border-box;
}

body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    line-height: 1.6;
    color: #333;
    background-color: #f8f9fa;
}

/* Navigation */
.navbar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 1rem 2rem;
    background-color: #2c3e50;
    color: white;
}

.nav-brand {
    font-size: 1.5rem;
    font-weight: bold;
}

.nav-links {
    list-style: none;
    display: flex;
    gap: 1.5rem;
}

.nav-links a {
    color: #ecf0f1;
    text-decoration: none;
    transition: color 0.3s;
}

.nav-links a:hover,
.nav-links a.active {
    color: #3498db;
}

/* Layout */
.container {
    max-width: 960px;
    margin: 0 auto;
    padding: 2rem;
}

/* Hero section */
.hero {
    text-align: center;
    padding: 4rem 2rem;
}

.hero h1 {
    font-size: 2.5rem;
    margin-bottom: 1rem;
    color: #2c3e50;
}

/* Footer */
.footer {
    text-align: center;
    padding: 2rem;
    background-color: #2c3e50;
    color: #ecf0f1;
    margin-top: 4rem;
}

/* Page content */
.page-content {
    padding: 2rem 0;
}

.page-content h2 {
    color: #2c3e50;
    margin-bottom: 1rem;
}

/* Form styles */
.form-group {
    margin-bottom: 1.5rem;
}

.form-group label {
    display: block;
    margin-bottom: 0.5rem;
    font-weight: 600;
}

.form-group input,
.form-group textarea {
    width: 100%;
    padding: 0.75rem;
    border: 1px solid #ddd;
    border-radius: 4px;
    font-size: 1rem;
}

.btn {
    display: inline-block;
    padding: 0.75rem 1.5rem;
    background-color: #3498db;
    color: white;
    border: none;
    border-radius: 4px;
    cursor: pointer;
    font-size: 1rem;
}

.btn:hover {
    background-color: #2980b9;
}
CSSEOF

    assert_file_exists "index.html"
    assert_file_exists "css/styles.css"

    # --- git-save ---
    step_header "Testing: git-save"
    teaching_note "Running: git-save -a -m 'feat: add landing page and CSS stylesheet'"

    local save_output
    save_output=$("${SCRIPTS_DIR}/git-save.sh" -a -m "feat: add landing page and CSS stylesheet" 2>&1)
    local save_code=$?

    echo "$save_output"
    assert_exit_code "git-save exits successfully" "$save_code"
    assert_clean_tree

    # --- git-push-pr ---
    step_header "Testing: git-push-pr"
    teaching_note "Running: git-push-pr --title 'Add landing page and CSS stylesheet'"

    local pr_output
    pr_output=$("${SCRIPTS_DIR}/git-push-pr.sh" --title "Add landing page and CSS stylesheet" 2>&1)
    local pr_code=$?

    echo "$pr_output"
    assert_exit_code "git-push-pr exits successfully" "$pr_code"

    # Verify PR exists
    local pr_state
    pr_state=$(gh pr view "$BRANCH" --json state -q .state 2>/dev/null || echo "NONE")
    assert_eq "PR exists and is open" "OPEN" "$pr_state"

    # --- Merge PR ---
    step_header "Merging PR"
    merge_current_pr "$BRANCH"

    # --- git-cleanup ---
    step_header "Testing: git-cleanup"
    teaching_note "Running: git-cleanup"
    teaching_note "This switches to main, pulls latest, and deletes the merged branch."

    # Update local main first so --merged check works
    git fetch origin main:main 2>/dev/null || git fetch origin

    local cleanup_output
    cleanup_output=$(printf 'y\ny\ny\n' | "${SCRIPTS_DIR}/git-cleanup.sh" 2>&1)
    local cleanup_code=$?

    echo "$cleanup_output"
    assert_exit_code "git-cleanup exits successfully" "$cleanup_code"
    assert_branch "main"
    assert_branch_deleted "$BRANCH"

    pause_if_interactive
}

# ==============================================================================
# PHASE 3: Feature — About Page
# ==============================================================================
phase_3_about_page() {
    phase_header 3 "Feature: About Page"

    teaching_note "Adding a new page follows the same workflow: start → save → push-pr → cleanup."

    local BRANCH="feature/add-about-page"

    # --- git-start ---
    step_header "Testing: git-start"

    local start_output
    start_output=$(echo "y" | "${SCRIPTS_DIR}/git-start.sh" "$BRANCH" 2>&1)
    local start_code=$?

    echo "$start_output"
    assert_exit_code "git-start exits successfully" "$start_code"
    assert_branch "$BRANCH"

    # --- Create about page ---
    step_header "Creating about page"

    mkdir -p pages

    cat > pages/about.html <<'HTMLEOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>About — Demo Website</title>
    <link rel="stylesheet" href="../css/styles.css">
</head>
<body>
    <nav class="navbar">
        <div class="nav-brand">Demo Site</div>
        <ul class="nav-links">
            <li><a href="../index.html">Home</a></li>
            <li><a href="about.html" class="active">About</a></li>
            <li><a href="contact.html">Contact</a></li>
        </ul>
    </nav>

    <main class="container">
        <section class="page-content">
            <h2>About Us</h2>
            <p>This is a demonstration website built entirely through
               git-workflow scripts. Each page was created on its own
               feature branch, committed with conventional commit messages,
               and merged via pull request.</p>
            <p>The workflow enforces best practices including branch naming
               conventions, code review through PRs, and clean commit history.</p>
        </section>
    </main>

    <footer class="footer">
        <p>&copy; 2025 Demo Website. Built with git-workflow scripts.</p>
    </footer>
</body>
</html>
HTMLEOF

    assert_file_exists "pages/about.html"

    # --- git-save ---
    step_header "Testing: git-save"

    local save_output
    save_output=$("${SCRIPTS_DIR}/git-save.sh" -a -m "feat: add about page" 2>&1)
    local save_code=$?

    echo "$save_output"
    assert_exit_code "git-save exits successfully" "$save_code"
    assert_clean_tree

    # --- git-push-pr ---
    step_header "Testing: git-push-pr"

    local pr_output
    pr_output=$("${SCRIPTS_DIR}/git-push-pr.sh" --title "Add about page" 2>&1)
    local pr_code=$?

    echo "$pr_output"
    assert_exit_code "git-push-pr exits successfully" "$pr_code"

    local pr_state
    pr_state=$(gh pr view "$BRANCH" --json state -q .state 2>/dev/null || echo "NONE")
    assert_eq "PR exists and is open" "OPEN" "$pr_state"

    # --- Merge + Cleanup ---
    step_header "Merging PR"
    merge_current_pr "$BRANCH"

    step_header "Testing: git-cleanup"
    git fetch origin main:main 2>/dev/null || git fetch origin

    local cleanup_output
    cleanup_output=$(printf 'y\ny\ny\n' | "${SCRIPTS_DIR}/git-cleanup.sh" 2>&1)
    local cleanup_code=$?

    echo "$cleanup_output"
    assert_exit_code "git-cleanup exits successfully" "$cleanup_code"
    assert_branch "main"
    assert_branch_deleted "$BRANCH"

    pause_if_interactive
}

# ==============================================================================
# PHASE 4: Feature — Contact Page + git-sync Demo
# ==============================================================================
phase_4_contact_page_and_sync() {
    phase_header 4 "Feature: Contact Page + git-sync Demo"

    teaching_note "This phase demonstrates git-sync: keeping your branch up to date"
    teaching_note "when other changes land on main while you're working."

    local BRANCH="feature/add-contact-page"

    # --- git-start ---
    step_header "Testing: git-start"

    local start_output
    start_output=$(echo "y" | "${SCRIPTS_DIR}/git-start.sh" "$BRANCH" 2>&1)
    local start_code=$?

    echo "$start_output"
    assert_exit_code "git-start exits successfully" "$start_code"
    assert_branch "$BRANCH"

    # --- Create contact page ---
    step_header "Creating contact page"

    mkdir -p pages

    cat > pages/contact.html <<'HTMLEOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Contact — Demo Website</title>
    <link rel="stylesheet" href="../css/styles.css">
</head>
<body>
    <nav class="navbar">
        <div class="nav-brand">Demo Site</div>
        <ul class="nav-links">
            <li><a href="../index.html">Home</a></li>
            <li><a href="about.html">About</a></li>
            <li><a href="contact.html" class="active">Contact</a></li>
        </ul>
    </nav>

    <main class="container">
        <section class="page-content">
            <h2>Contact Us</h2>
            <form class="contact-form" id="contactForm">
                <div class="form-group">
                    <label for="name">Name</label>
                    <input type="text" id="name" name="name" required>
                </div>
                <div class="form-group">
                    <label for="email">Email</label>
                    <input type="email" id="email" name="email" required>
                </div>
                <div class="form-group">
                    <label for="message">Message</label>
                    <textarea id="message" name="message" rows="5" required></textarea>
                </div>
                <button type="submit" class="btn">Send Message</button>
            </form>
        </section>
    </main>

    <footer class="footer">
        <p>&copy; 2025 Demo Website. Built with git-workflow scripts.</p>
    </footer>
</body>
</html>
HTMLEOF

    # --- git-save (commit our changes) ---
    step_header "Testing: git-save"

    local save_output
    save_output=$("${SCRIPTS_DIR}/git-save.sh" -a -m "feat: add contact page with form" 2>&1)
    local save_code=$?

    echo "$save_output"
    assert_exit_code "git-save exits successfully" "$save_code"
    assert_clean_tree

    # --- Simulate a teammate's change landing on main ---
    step_header "Simulating a teammate's commit on main"

    teaching_note "While you worked on the contact page, a teammate merged a CHANGELOG."
    teaching_note "We simulate this by creating a file on main via the GitHub API."

    local changelog_content
    changelog_content=$(printf '# Changelog\n\n## v0.1.0\n\n- Initial landing page\n- About page\n' | base64)

    local api_output
    api_output=$(gh api "repos/${OWNER_REPO}/contents/CHANGELOG.md" \
        --method PUT \
        --field message="docs: add changelog" \
        --field content="${changelog_content}" \
        --field branch="main" 2>&1) || {
        warn "GitHub API call failed — git-sync will still run but may not show divergence."
    }

    if echo "$api_output" | grep -q '"sha"' 2>/dev/null; then
        ok "CHANGELOG.md created on main via GitHub API"
    fi

    # --- git-sync ---
    step_header "Testing: git-sync"

    teaching_note "git-sync rebases your branch on top of the latest main."
    teaching_note "Running: git-sync"

    local sync_output
    sync_output=$("${SCRIPTS_DIR}/git-sync.sh" 2>&1)
    local sync_code=$?

    echo "$sync_output"
    assert_exit_code "git-sync exits successfully" "$sync_code"
    assert_branch "$BRANCH"

    # Verify CHANGELOG.md is now in our branch (pulled from main)
    if [[ -f "CHANGELOG.md" ]]; then
        assert "CHANGELOG.md from main is present after sync" "pass"
    else
        assert "CHANGELOG.md from main is present after sync" "fail" "file not found"
    fi

    # --- git-push-pr ---
    step_header "Testing: git-push-pr"

    local pr_output
    pr_output=$("${SCRIPTS_DIR}/git-push-pr.sh" --title "Add contact page with form" 2>&1)
    local pr_code=$?

    echo "$pr_output"
    assert_exit_code "git-push-pr exits successfully" "$pr_code"

    local pr_state
    pr_state=$(gh pr view "$BRANCH" --json state -q .state 2>/dev/null || echo "NONE")
    assert_eq "PR exists and is open" "OPEN" "$pr_state"

    # --- Merge + Cleanup ---
    step_header "Merging PR"
    merge_current_pr "$BRANCH"

    step_header "Testing: git-cleanup"
    git fetch origin main:main 2>/dev/null || git fetch origin

    local cleanup_output
    cleanup_output=$(printf 'y\ny\ny\n' | "${SCRIPTS_DIR}/git-cleanup.sh" 2>&1)
    local cleanup_code=$?

    echo "$cleanup_output"
    assert_exit_code "git-cleanup exits successfully" "$cleanup_code"
    assert_branch "main"
    assert_branch_deleted "$BRANCH"

    pause_if_interactive
}

# ==============================================================================
# PHASE 5: Feature — JavaScript + git-status-report
# ==============================================================================
phase_5_javascript() {
    phase_header 5 "Feature: JavaScript + Status Report"

    teaching_note "This phase adds JavaScript and demonstrates git-status-report."

    local BRANCH="feature/add-javascript"

    # --- git-start ---
    step_header "Testing: git-start"

    local start_output
    start_output=$(echo "y" | "${SCRIPTS_DIR}/git-start.sh" "$BRANCH" 2>&1)
    local start_code=$?

    echo "$start_output"
    assert_exit_code "git-start exits successfully" "$start_code"
    assert_branch "$BRANCH"

    # --- Create JavaScript ---
    step_header "Creating JavaScript file"

    mkdir -p js

    cat > js/main.js <<'JSEOF'
/**
 * Demo Website — Main JavaScript
 * Handles mobile navigation and form validation.
 */

document.addEventListener("DOMContentLoaded", function () {

    // Mobile nav toggle
    const navLinks = document.querySelector(".nav-links");
    const navBrand = document.querySelector(".nav-brand");

    if (navBrand && navLinks) {
        navBrand.addEventListener("click", function () {
            navLinks.classList.toggle("nav-open");
        });
    }

    // Contact form validation
    const form = document.getElementById("contactForm");
    if (form) {
        form.addEventListener("submit", function (event) {
            event.preventDefault();

            var name = document.getElementById("name").value.trim();
            var email = document.getElementById("email").value.trim();
            var message = document.getElementById("message").value.trim();

            if (!name || !email || !message) {
                alert("Please fill in all fields.");
                return;
            }

            if (!isValidEmail(email)) {
                alert("Please enter a valid email address.");
                return;
            }

            alert("Thank you, " + name + "! Your message has been sent.");
            form.reset();
        });
    }

    function isValidEmail(email) {
        return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
    }
});
JSEOF

    # Add script tag to index.html
    sed -i.bak 's|</body>|    <script src="js/main.js"></script>\n</body>|' index.html && rm -f index.html.bak

    assert_file_exists "js/main.js"

    # --- git-save ---
    step_header "Testing: git-save"

    local save_output
    save_output=$("${SCRIPTS_DIR}/git-save.sh" -a -m "feat: add JavaScript for nav toggle and form validation" 2>&1)
    local save_code=$?

    echo "$save_output"
    assert_exit_code "git-save exits successfully" "$save_code"
    assert_clean_tree

    # --- git-status-report ---
    step_header "Testing: git-status-report"

    teaching_note "git-status-report gives you a comprehensive overview of your repo state."
    teaching_note "Running: git-status-report --all-branches"

    local report_output
    report_output=$("${SCRIPTS_DIR}/git-status-report.sh" --all-branches 2>&1)
    local report_code=$?

    echo "$report_output"
    assert_exit_code "git-status-report exits successfully" "$report_code"
    assert_contains "Report shows branch info" "$report_output" "Branch"
    assert_contains "Report shows working tree" "$report_output" "Working Tree"
    assert_contains "Report shows recent commits" "$report_output" "Recent Commits"

    # --- git-push-pr ---
    step_header "Testing: git-push-pr"

    local pr_output
    pr_output=$("${SCRIPTS_DIR}/git-push-pr.sh" --title "Add JavaScript for nav and form validation" 2>&1)
    local pr_code=$?

    echo "$pr_output"
    assert_exit_code "git-push-pr exits successfully" "$pr_code"

    local pr_state
    pr_state=$(gh pr view "$BRANCH" --json state -q .state 2>/dev/null || echo "NONE")
    assert_eq "PR exists and is open" "OPEN" "$pr_state"

    # --- Merge + Cleanup ---
    step_header "Merging PR"
    merge_current_pr "$BRANCH"

    step_header "Testing: git-cleanup"
    git fetch origin main:main 2>/dev/null || git fetch origin

    local cleanup_output
    cleanup_output=$(printf 'y\ny\ny\n' | "${SCRIPTS_DIR}/git-cleanup.sh" 2>&1)
    local cleanup_code=$?

    echo "$cleanup_output"
    assert_exit_code "git-cleanup exits successfully" "$cleanup_code"
    assert_branch "main"
    assert_branch_deleted "$BRANCH"

    pause_if_interactive
}

# ==============================================================================
# PHASE 6: Bugfix — CSS Improvement
# ==============================================================================
phase_6_bugfix() {
    phase_header 6 "Bugfix: CSS Responsive Fix"

    teaching_note "Bug fixes use the same workflow but with a 'bugfix/' branch prefix"
    teaching_note "and a 'fix:' commit message prefix."

    local BRANCH="bugfix/fix-responsive-nav"

    # --- git-start ---
    step_header "Testing: git-start (bugfix)"

    local start_output
    start_output=$(echo "y" | "${SCRIPTS_DIR}/git-start.sh" "$BRANCH" 2>&1)
    local start_code=$?

    echo "$start_output"
    assert_exit_code "git-start exits successfully" "$start_code"
    assert_branch "$BRANCH"

    # --- Fix CSS ---
    step_header "Applying CSS bugfix"

    cat >> css/styles.css <<'CSSEOF'

/* Responsive fix — mobile navigation */
@media (max-width: 768px) {
    .navbar {
        flex-direction: column;
        gap: 1rem;
    }

    .nav-links {
        flex-direction: column;
        align-items: center;
        gap: 0.75rem;
        display: none;
    }

    .nav-links.nav-open {
        display: flex;
    }

    .hero h1 {
        font-size: 1.75rem;
    }
}
CSSEOF

    # --- git-save ---
    step_header "Testing: git-save (bugfix)"

    local save_output
    save_output=$("${SCRIPTS_DIR}/git-save.sh" -a -m "fix: add responsive navigation for mobile devices" 2>&1)
    local save_code=$?

    echo "$save_output"
    assert_exit_code "git-save exits successfully" "$save_code"
    assert_clean_tree

    local last_msg
    last_msg=$(git log -1 --format="%s" 2>/dev/null)
    assert_contains "Commit uses 'fix:' prefix" "$last_msg" "^fix:"

    # --- git-push-pr ---
    step_header "Testing: git-push-pr (bugfix)"

    local pr_output
    pr_output=$("${SCRIPTS_DIR}/git-push-pr.sh" --title "Fix responsive navigation for mobile" 2>&1)
    local pr_code=$?

    echo "$pr_output"
    assert_exit_code "git-push-pr exits successfully" "$pr_code"

    local pr_state
    pr_state=$(gh pr view "$BRANCH" --json state -q .state 2>/dev/null || echo "NONE")
    assert_eq "Bugfix PR exists and is open" "OPEN" "$pr_state"

    # --- Merge + Cleanup ---
    step_header "Merging PR"
    merge_current_pr "$BRANCH"

    step_header "Testing: git-cleanup"
    git fetch origin main:main 2>/dev/null || git fetch origin

    local cleanup_output
    cleanup_output=$(printf 'y\ny\ny\n' | "${SCRIPTS_DIR}/git-cleanup.sh" 2>&1)
    local cleanup_code=$?

    echo "$cleanup_output"
    assert_exit_code "git-cleanup exits successfully" "$cleanup_code"
    assert_branch "main"
    assert_branch_deleted "$BRANCH"

    pause_if_interactive
}

# ==============================================================================
# PHASE 7: Hotfix Simulation
# ==============================================================================
phase_7_hotfix() {
    phase_header 7 "Hotfix: Fix Broken Footer Link"

    teaching_note "Hotfixes are emergency production fixes created directly from main."
    teaching_note "Normally you would run: git-hotfix --desc fix-footer-link"
    teaching_note "The git-hotfix script guides you interactively through the full flow."
    teaching_note "Here we replicate each step to demonstrate what happens behind the scenes."

    local BRANCH="hotfix/fix-footer-link"

    # --- Step 1: Create hotfix branch from main (what git-hotfix does) ---
    step_header "Step 1: Create hotfix branch from main"

    teaching_note "git-hotfix creates a branch from main (not your current branch)."
    teaching_note "Equivalent to: git-start hotfix/fix-footer-link"

    local start_output
    start_output=$(echo "y" | "${SCRIPTS_DIR}/git-start.sh" "$BRANCH" 2>&1)
    local start_code=$?

    echo "$start_output"
    assert_exit_code "git-start (hotfix) exits successfully" "$start_code"
    assert_branch "$BRANCH"

    # --- Step 2: Apply the fix ---
    step_header "Step 2: Apply the emergency fix"

    teaching_note "git-hotfix pauses here and waits for you to make your fix."
    teaching_note "We're fixing a typo in the footer copyright year."

    # Fix the footer in index.html
    sed -i.bak 's/&copy; 2025/\&copy; 2025-2026/' index.html && rm -f index.html.bak

    ok "Footer updated: copyright now shows 2025-2026"

    # --- Step 3: Commit with fix: prefix ---
    step_header "Step 3: Commit the hotfix"

    teaching_note "git-hotfix auto-stages everything and prompts for a fix: commit message."
    teaching_note "Equivalent to: git-save -a -m 'fix: update footer copyright year'"

    local save_output
    save_output=$("${SCRIPTS_DIR}/git-save.sh" -a -m "fix: update footer copyright year range" 2>&1)
    local save_code=$?

    echo "$save_output"
    assert_exit_code "git-save (hotfix) exits successfully" "$save_code"
    assert_clean_tree

    # --- Step 4: Push and create critical PR ---
    step_header "Step 4: Push and create PR (marked critical)"

    teaching_note "git-hotfix pushes and creates a PR automatically."
    teaching_note "Equivalent to: git-push-pr --title 'HOTFIX: fix footer copyright'"

    local pr_output
    pr_output=$("${SCRIPTS_DIR}/git-push-pr.sh" --title "HOTFIX: fix footer copyright year range" 2>&1)
    local pr_code=$?

    echo "$pr_output"
    assert_exit_code "git-push-pr (hotfix) exits successfully" "$pr_code"

    local pr_state
    pr_state=$(gh pr view "$BRANCH" --json state -q .state 2>/dev/null || echo "NONE")
    assert_eq "Hotfix PR exists and is open" "OPEN" "$pr_state"

    # --- Merge + Cleanup ---
    step_header "Merging hotfix PR"
    teaching_note "Hotfixes should be reviewed and merged ASAP."
    merge_current_pr "$BRANCH"

    step_header "Testing: git-cleanup (hotfix)"
    git fetch origin main:main 2>/dev/null || git fetch origin

    local cleanup_output
    cleanup_output=$(printf 'y\ny\ny\n' | "${SCRIPTS_DIR}/git-cleanup.sh" 2>&1)
    local cleanup_code=$?

    echo "$cleanup_output"
    assert_exit_code "git-cleanup (hotfix) exits successfully" "$cleanup_code"
    assert_branch "main"
    assert_branch_deleted "$BRANCH"

    pause_if_interactive
}

# ==============================================================================
# PHASE 8: Final Status Report & Batch Cleanup
# ==============================================================================
phase_8_final_report() {
    phase_header 8 "Final Status Report"

    teaching_note "git-status-report gives you a full picture of your repository."
    teaching_note "Running: git-status-report --all-branches --prs"

    # Pull latest main
    git pull origin main 2>/dev/null

    step_header "Testing: git-status-report (full)"

    local report_output
    report_output=$("${SCRIPTS_DIR}/git-status-report.sh" --all-branches --prs 2>&1)
    local report_code=$?

    echo "$report_output"
    assert_exit_code "git-status-report (full) exits successfully" "$report_code"
    assert_contains "Report shows branch info" "$report_output" "Branch"
    assert_contains "Report shows suggested actions" "$report_output" "Suggested Actions"

    # --- Test cleanup --prune-only ---
    step_header "Testing: git-cleanup --prune-only"

    teaching_note "git-cleanup --prune-only removes stale remote-tracking references."

    local prune_output
    prune_output=$("${SCRIPTS_DIR}/git-cleanup.sh" --prune-only 2>&1)
    local prune_code=$?

    echo "$prune_output"
    assert_exit_code "git-cleanup --prune-only exits successfully" "$prune_code"

    # Verify we're still on main with a clean state
    assert_branch "main"
    assert_clean_tree

    pause_if_interactive
}

# ==============================================================================
# PHASE 9: Summary & Scorecard
# ==============================================================================
phase_9_summary() {
    phase_header 9 "Test Results Summary"

    echo -e "${BOLD}  Scripts Tested:${NC}"
    echo -e "    ${GREEN}✓${NC} git-start.sh     — Branch creation with naming conventions"
    echo -e "    ${GREEN}✓${NC} git-save.sh      — Staging and conventional commits"
    echo -e "    ${GREEN}✓${NC} git-sync.sh      — Rebasing on latest base branch"
    echo -e "    ${GREEN}✓${NC} git-push-pr.sh   — Push and PR creation"
    echo -e "    ${GREEN}✓${NC} git-cleanup.sh   — Post-merge branch cleanup"
    echo -e "    ${GREEN}✓${NC} git-status-report.sh — Repository status overview"
    echo -e "    ${GREEN}✓${NC} git-hotfix.sh    — Emergency hotfix workflow (simulated)"
    echo ""

    echo -e "${BOLD}  Website Built:${NC}"
    echo "    index.html          — Landing page"
    echo "    css/styles.css      — Stylesheet (with responsive fix)"
    echo "    js/main.js          — JavaScript (nav toggle + form validation)"
    echo "    pages/about.html    — About page"
    echo "    pages/contact.html  — Contact page"
    echo "    CHANGELOG.md        — Changelog (added via teammate simulation)"
    echo "    README.md           — Project readme"
    echo ""

    echo -e "${BOLD}  Workflow Patterns Demonstrated:${NC}"
    echo "    1. Feature branch  → commit → PR → merge → cleanup"
    echo "    2. Syncing with upstream changes (git-sync)"
    echo "    3. Bugfix workflow (bugfix/ prefix + fix: commit)"
    echo "    4. Hotfix workflow (hotfix/ prefix, from main)"
    echo "    5. Status reporting and branch overview"
    echo "    6. Batch cleanup of stale branches"
    echo ""

    # Scorecard
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
    echo -e "  ${BOLD}TEST SCORECARD${NC}"
    echo ""
    echo -e "    Total:  ${BOLD}${TOTAL}${NC}"
    echo -e "    Passed: ${GREEN}${BOLD}${PASS}${NC}"
    echo -e "    Failed: ${RED}${BOLD}${FAIL}${NC}"
    echo ""

    if [[ $FAIL -eq 0 ]]; then
        echo -e "  ${GREEN}${BOLD}ALL TESTS PASSED${NC}"
    else
        echo -e "  ${RED}${BOLD}SOME TESTS FAILED${NC}"
        echo ""
        echo -e "  ${BOLD}Failed tests:${NC}"
        for entry in "${TEST_LOG[@]}"; do
            if [[ "$entry" == FAIL:* ]]; then
                echo -e "    ${RED}✗${NC} ${entry#FAIL: }"
            fi
        done
    fi

    echo ""
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""

    if [[ -n "$OWNER_REPO" ]]; then
        echo -e "  View the repository: ${BOLD}https://github.com/${OWNER_REPO}${NC}"
        echo -e "  View closed PRs:     ${BOLD}https://github.com/${OWNER_REPO}/pulls?q=is%3Aclosed${NC}"
        echo ""
    fi

    if $KEEP_DIR; then
        echo -e "  Working directory preserved: ${BOLD}${WORK_DIR}/repo${NC}"
    else
        echo -e "  ${DIM}Cleaning up working directory...${NC}"
        rm -rf "$WORK_DIR"
        echo -e "  ${DIM}Done.${NC}"
    fi

    echo ""

    # Exit with failure code if any tests failed
    if [[ $FAIL -gt 0 ]]; then
        exit 1
    fi
}

# ==============================================================================
# Cleanup trap
# ==============================================================================
cleanup_on_exit() {
    local exit_code=$?
    if [[ $exit_code -ne 0 && -n "$WORK_DIR" ]]; then
        echo ""
        echo -e "${YELLOW}  Script exited with errors.${NC}"
        if [[ -d "$WORK_DIR" ]]; then
            echo -e "${YELLOW}  Working directory preserved for debugging: ${WORK_DIR}/repo${NC}"
        fi
    fi
}
trap cleanup_on_exit EXIT

# ==============================================================================
# Main
# ==============================================================================
main() {
    parse_args "$@"

    echo ""
    echo -e "${BOLD}${MAGENTA}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${MAGENTA}║        Git Workflow Scripts — Demo & Test Suite              ║${NC}"
    echo -e "${BOLD}${MAGENTA}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "  Repository:   ${BOLD}${REPO_URL}${NC}"
    echo -e "  Scripts:      ${BOLD}${SCRIPTS_DIR}${NC}"
    echo -e "  Interactive:  ${BOLD}${INTERACTIVE}${NC}"
    echo -e "  Skip merge:   ${BOLD}${SKIP_MERGE}${NC}"
    echo ""

    phase_0_prerequisites
    phase_1_clone_and_init
    phase_2_html_structure
    phase_3_about_page
    phase_4_contact_page_and_sync
    phase_5_javascript
    phase_6_bugfix
    phase_7_hotfix
    phase_8_final_report
    phase_9_summary
}

main "$@"
