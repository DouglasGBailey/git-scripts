# Git Scripts — Full Workflow Guide


## Command summary:

* when in local repo dir, which contains the hidden file called:   .git
* git start feature/mybranch1
* make changes 
    * touch test3.txt test4.txt
    mkdir testdir1
    touch tesdir/test5.txt
* git save -a -m "feat: my branch 1 adding 2 files"
* git sync
* git push-pr

* Merge the PR on GitHub
1. Open the PR URL in your browser
2. Optionally inspect the proposed changes by clicking on the 'Files changed' tab
3. Click the green **"Squash and merge"** button
   - If it shows a different option (e.g. "Create a merge commit"), click the **dropdown arrow** next to it and select **"Squash and merge"**
4. The commit message should already say `feat: my branch 1 adding 2 files` — edit if needed
5. Click **"Confirm squash and merge"**
6. GitHub will offer a **"Delete branch"** button — do not click it

* git status-report

* git cleanup
   Answer y to both requests to delete the branch

* git log --oneline -5
   Confirms push




## Prerequisites

- Git scripts installed in `~/bin/` and on your PATH
- GitHub CLI (`gh`) installed and authenticated: `gh auth login`
- A GitHub repo to work with


## Complete Workflow: Clone to Cleanup

### 1. Clone and enter the repo

```bash
mkdir ~/git-scripts-practice
cd ~/git-scripts-practice
```

IF THE REPO HAS NOT YET BEEN CLONED:
```bash
git clone https://github.com/DouglasGBailey/git-script-demo-clone.git
cd git-script-demo-clone
```

OR

IF THE REPO HAS BEEN CLONED:
```bash
cd git-script-demo-clone
git pull
```


### 2. Create a feature branch

```bash
git start feature/mybranch1
```

The branch will be created automatically after displaying the branch name and base branch.

### 3. Make your changes

```bash
touch test3.txt test4.txt
```

### 4. Commit

```bash
git save -a -m "feat: my branch 1 adding 2 files"
```

- `-a` stages all changes (including new untracked files)
- `-m` provides the commit message in conventional commit format

### 5. Sync with main (recommended)

```bash
git sync
```

This rebases your branch on the latest main. Recommended before pushing, especially if others have pushed to main since you branched.

### 6. Push and create a PR

```bash
git push-pr
```

At the prompts:

```
PR title [Mybranch1]: feat: my branch 1 adding 2 files
Create this PR? [y/N]: y
```

Copy the PR URL that is printed (e.g. `https://github.com/dgb22736/test20/pull/1`).

---

### 7. Merge the PR on GitHub

1. Open the PR URL in your browser
2. Optionally inspect the proposed changes by clicking on the 'Files changed' tab
3. Click the green **"Squash and merge"** button
   - If it shows a different option (e.g. "Create a merge commit"), click the **dropdown arrow** next to it and select **"Squash and merge"**
3. The commit message should already say `feat: my branch 1 adding 2 files` — edit if needed
4. Click **"Confirm squash and merge"**
5. GitHub will offer a **"Delete branch"** button — you can click it or leave it (cleanup handles it either way)

---

### 8. Clean up

```bash
git cleanup
```

At the prompts:

```
Proceed with cleanup? [y/N]: y
Also delete remote branch 'origin/feature/mybranch1'? [y/N]: n
```

> Say `n` if you already deleted the branch on GitHub. Say `y` if you didn't.

Expected output:

```
=== Branch Cleanup ===

Branch to delete: feature/mybranch1
Switching to:     main

ℹ  Branch was squash-merged (PR #1)
✔  Branch has been merged into main
Proceed with cleanup? [y/N]: y
✔  Local branch 'feature/mybranch1' deleted
✔  Cleanup complete!

You are now on: main
```

### 9. Verify

```bash
git log --oneline -5
```

You should see one squash-merge commit with `feat: my branch 1 adding 2 files` on main.

---

## Working on Multiple Branches

You can work on two (or more) feature branches in parallel. The key command is `git switch`, which safely stashes your uncommitted work before switching.

### Example: Parallel features

```bash
# Start your first feature
git start feature/login-page
touch login.html login.css
git save -a -m "feat: add login page scaffold"

# Need to start a second feature — switch away
git switch main                          # stashes uncommitted work automatically
git start feature/dashboard

# Work on the dashboard
touch dashboard.html
git save -a -m "feat: add dashboard layout"

# Switch back to the login feature
git switch feature/login-page            # restores any stashed work
```

### Key points

- **Auto-stash**: If you have uncommitted changes when you switch, they are stashed automatically and restored when you come back.
- **Interactive mode**: Run `git switch` with no arguments to pick from a list of your local branches.
- **Sync after switching**: Use `git switch --sync feature/login-page` to rebase onto the latest main immediately after switching.
- **Branch must exist**: `git switch` only switches to *existing* local branches. To create a new one, use `git start`.

---

## Quick Reference

| Step | Command | What it does |
|------|---------|--------------|
| One-time setup | `git setup` | Configure git identity, defaults, SSH, aliases |
| Create branch | `git start` | Branch from main with naming conventions |
| Switch branch | `git switch` | Switch to an existing branch (auto-stash) |
| Commit | `git save -a -m "feat: ..."` | Stage all + commit with conventional format |
| Sync with main | `git sync` | Rebase your branch on latest main |
| Push + PR | `git push-pr` | Push to remote and create a pull request |
| Status check | `git status-report` | Overview of repo state |
| Cleanup | `git cleanup` | Delete merged branch, prune, back to main |
| Emergency fix | `git hotfix` | All-in-one hotfix workflow |

## Conventional Commit Types

| Type | Use for |
|------|---------|
| `feat` | A new feature |
| `fix` | A bug fix |
| `docs` | Documentation only |
| `refactor` | Code change (no feature/fix) |
| `test` | Adding/updating tests |
| `chore` | Maintenance tasks |
| `style` | Formatting, whitespace |
| `perf` | Performance improvement |
| `ci` | CI/CD changes |
| `build` | Build system changes |
| `revert` | Reverting a previous commit |

## Branch Naming

Format: `<type>/<optional-ticket>-<description>`

Examples:

```
feature/PROJ-123-add-login
bugfix/fix-header-overlap
hotfix/critical-auth-crash
docs/update-api-readme
refactor/simplify-auth-flow
```

## Notes

- **Squash and merge** is the recommended PR merge strategy — it keeps main history clean with one commit per feature
- `git sync` is optional but recommended before `git push-pr` if others have pushed to main
- All scripts support `--dry-run` to preview what they'll do without making changes
- All scripts support `--help` for usage details
