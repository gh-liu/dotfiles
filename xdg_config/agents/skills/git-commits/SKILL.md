---
name: git-commits
description: Split changes into atomic commits, fold follow-up edits into unpushed local commits with git-absorb or fixup, and write or review commit messages. Use when staging and committing changes, splitting commits, absorbing or fixing up local commits, or drafting or reviewing commit messages, rather than for code reviews, pull request descriptions, or branch and worktree management.
---

# Git commits

Keep git history atomic, reviewable, and consistent with repository conventions and commit templates. When asked only to draft or review a commit message, reply without running git mutations.

## Plan commits before staging

- Inspect `git status`, `git diff --cached`, `git diff`, and `git log --oneline <base>..HEAD` (or recent commits) before staging.
- If pending edits fix, complete, or refine an unpushed local commit (review feedback, typo, or missing test), stop before creating a new commit and propose folding them with `git-absorb`, `--fixup`, or `--amend`; wait for confirmation before rewriting history.
- Partition remaining changes by logical purpose before staging. Separate unrelated work—refactors, formatting/lint churn, config or dependency updates, docs, and independent fixes or features—into distinct commits rather than one catch-all commit.
- Keep every commit buildable by pairing an API or contract change with required caller updates.

## Stage and commit atomically

- Stage explicit paths or hunks, preserving existing staging. Never run `git add -A` or `git add .` blindly when untracked, generated, or sensitive files may exist. Clarify first if staged changes conflict with the requested scope.
- When one file mixes unrelated edits in a non-interactive shell, export `git diff -- <path>`, keep only target hunks, and stage them with `git apply --cached --recount` instead of `git add -p` or staging the whole file.
- Review `git diff --cached` before running `git commit`. Never pass `--no-verify` unless explicitly requested, or `--amend` unless asked or confirmed. On hook failure, fix and re-stage in-scope causes, or report the blocking hook and reason.
- Run applicable build and test checks on committed code; when splitting commits and unstaged edits could mask an intermediate failure, verify that snapshot in a temporary clean worktree and remove it afterward. Report missing dependencies or configuration blocking a check.
- Confirm each commit with `git show --stat -1` and `git status --short`.

## Fold follow-up edits into local commits

- Rewrite unpushed local commits only when asked or confirmed. Record `<base>` (the parent of the earliest target) and inspect `git log --oneline <base>..HEAD` (or `-n 1 HEAD`).
- Stop if any commit in `<base>..HEAD` (or `HEAD` for `--amend`) is a merge (`git rev-list --merges <base>..HEAD` or `--no-walk --merges HEAD`) or a target appears in `git branch -r --contains <sha>` across fetched `refs/remotes/*` (not only `@{u}`). Confirm first if a configured remote has missing or stale tracking refs.
- **Earlier local commits (`git-absorb` preferred):** Stage the follow-up edits first, preview with `git absorb --dry-run --base <base>`, and run `git absorb --base <base>` without blind `-w`/`--whole-file` or `-f`/`--force`. Check `git log --oneline <base>..HEAD` and `git status --short` (undo before rebasing via `git reset --soft PRE_ABSORB_HEAD`).
- **Single known target or leftover hunks:** For `HEAD` only, stage the changes and run `git commit --amend` (or `--amend --no-edit` if the message still matches). For a specific earlier commit—or staged hunks `git-absorb` skipped—run `git commit --fixup=<sha>`.
- **Autosquash:** Unstage or commit non-fixup staged edits so the index is clean, then fold with `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash --autostash <base>` (omit `--autostash` if clean). On conflict, run `git rebase --abort`, report the conflicting commit, and confirm instead of force-resolving.
- Re-run applicable build and test checks, confirm updated messages still match their diffs, and check `git log --stat <base>..HEAD` and `git status --short`.

## Write clear commit messages

Match recent subject formats (`scope: subject` or `type(scope): subject`). For Conventional Commits, pick a type (`fix`, `feat`, etc.) and a scope for the affected component. Write imperative subjects (*"If applied, this commit will `<subject>`"*), around 50 characters, no trailing period, with a blank line before the body.

A subject alone suffices for a simple change. When no body template exists and motivation needs explaining, state *what* and *why* instead of restating the diff. Format `Problem` and `Solution` independently: use prose for a single point, and bullets whenever a section covers multiple distinct points instead of packing them into one paragraph:

- **Problem:** What happens, under which conditions, and who it affects (or what users could not do); verify it still makes sense under a different solution.
- **Solution:** How the change resolves it, checking scope claims against the diff and performance claims against measurements.

```text
fix(export): preserve leading zeros in account IDs

Problem:
Exporting account ID 00123 produces 123 in the CSV. On import, that row
no longer matches the original account.

Solution:
- Write the account ID to the CSV using its original string value.
- Add a round-trip test that exports and imports account ID 00123.
```

References: Chris Beams, *How to Write a Git Commit Message*; Scott Chacon and Ben Straub, *Pro Git*; Kim Herzig and Andreas Zeller, *The Impact of Tangled Code Changes* (MSR 2013).
