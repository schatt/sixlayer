# Issue-linked work: `wip/` branch + optional worktree

**Policy:** All work tied to a **numbered GitHub issue** is implemented on **`wip/<issue-slug>`** before landing on `next` / `main`. See [.cursor/rules/github-issue-workflow.mdc](../../.cursor/rules/github-issue-workflow.mdc) and `PROJECT_RULES.md` → Git Workflow.

## Create a dedicated worktree (recommended)

From your **primary** clone (not inside another worktree), with `next` up to date:

```bash
cd /path/to/sixlayer
git fetch origin next
git worktree add --no-track /path/to/sixlayer-wip-<ISSUE> -b wip/<ISSUE>-<short-slug> origin/next
cd /path/to/sixlayer-wip-<ISSUE>
git push all HEAD
git fetch origin
git branch --set-upstream-to=origin/wip/<ISSUE>-<short-slug>
```

`--no-track` is required. `git worktree add -b wip/… origin/next` (or `all/next`) otherwise sets `merge = refs/heads/next`, and SourceTree will report the issue branch as N behind `next` for its whole life (#459). `git push all` does not set `branch.*.merge` — set the matching `origin/wip/…` upstream after the first push.

- Use a path **outside** the main repo tree (sibling directory is fine).
- **Branch name** should include the issue number (e.g. `wip/280-agent-wip-worktree-checklist`).

**Temp checkout, durable remote:** worktree directories are ephemeral (multi-machine, wiped on reset). Commit and push on the `wip/` branch after every edit; do not rely on local-only state in the worktree path.

## Day-to-day on the `wip/` checkout

```bash
# All commits for this issue happen here; message footer: Refs #280 / Fixes #280
git add <paths>
git commit -m "type(scope): …

Refs #280"
git push all HEAD   # pushes current wip branch
```

## Land on `next` (default: `--no-ff` merge)

When the `wip/` branch is ready:

1. Merge `next` into `wip/` (worktree), push.
2. **Run Quality Check (`/2` skill) on the `wip/` tip** — paste the five-header verdicts in the **agent chat** and post a standalone **`## Quality Check`** issue comment (GitHub alone is not enough; do not title the GitHub comment `/2` — #657); fix all in-scope findings on that same `wip/` **before** the next step. Do not land and Quality Check later.
3. **Ask the user which landing path to use** (PR + Greptile gate, or local `--no-ff` merge). Default is the local merge if the user does not choose the PR path.
4. Local merge (default):

```bash
cd /path/to/sixlayer          # primary clone
git checkout next
git pull all next
git merge --no-ff wip/280-agent-wip-worktree-checklist -m "Merge wip/280-agent-wip-worktree-checklist

Refs #280"
git push all next
```

### Optional: PR + Greptile gate (only if the user opts in)

Only when the user chooses this at step 3:

```bash
gh pr create --base next --head wip/280-agent-wip-worktree-checklist \
  --title "<issue title>" --body-file <file with: Resolves #280, Quality Check link, test result>
Development/scripts/greptile_review_gate.sh <pr>   # 0 pass, 1 unresolved findings, 2 absent/pending/failed, 3 usage
gh pr merge <pr> --merge            # never --squash / --rebase; no --delete-branch (retire handles it)
cd /path/to/sixlayer && git checkout next && git pull --ff-only origin next && git push all next
```

The gate waits for the *Greptile Review* check on the PR's current head SHA, then fails on any unresolved Greptile review thread. Fix or answer every thread (reply, then resolve), push, and re-run. Triage rules are in `github-issue-workflow.mdc` → **Greptile review gate**.

Then follow **Worklist closure** in `github-issue-workflow.mdc`: `Development/scripts/retire_wip_branch.sh <slug>` (publish `done/` to remotes, delete remote `wip/`, remove the worktree, delete the unused local `done/` branch), then final issue comment + close. On the PR path, retire only **after** the PR is merged.

## Remove the worktree (after merge + rename)

```bash
cd /path/to/sixlayer
git worktree remove /path/to/sixlayer-wip-<ISSUE>
```

Do **not** delete `DerivedData` manually; use Xcode clean or `xcodebuild clean` if needed.
