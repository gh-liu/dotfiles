---
name: git-commit
description: Split changes into atomic commits, fold follow-up edits into unpushed local commits with git-absorb or fixup, and write or review commit messages. Use when staging and committing changes, splitting commits, absorbing or fixing up local commits, or drafting or reviewing commit messages, rather than for code reviews, pull request descriptions, or branch and worktree management.
metadata:
  kind: tactic
---

# Git commit

Keep git history atomic, reviewable, and consistent with repository conventions and commit templates. When asked only to draft or review a commit message, reply without running git mutations.

## Plan commits before staging

- Inspect `git status`, `git diff --cached`, `git diff`, and `git log --oneline <base>..HEAD` (or recent commits) before staging.
- If pending edits fix, complete, or refine an unpushed local commit (review feedback, typo, or missing test), stop before creating a new commit and propose folding them with `git-absorb`, `--fixup`, or `--amend`; wait for confirmation before rewriting history.
- Split by logical purpose, not file type. Keep a behavior change with the caller updates, tests, and documentation needed to make that commit buildable and accurate. Split independent edits even when they touch the same file.
- Use rollback as a boundary check: if a CLI flag rename is reverted, its README example must revert too. An unrelated installation correction in the same README should survive, so commit it separately.
- Make dependencies between atomic commits or PRs explicit so each unit can be validated on its minimal dependency set, merged in order, and reverted independently, followed by integrated verification on the full stack.

## Stage and commit atomically

- Commit on the current checked-out branch by default; do not create a new branch (including temporary rewrite or backup branches) unless explicitly requested.
- Stage explicit paths or hunks, preserving existing staging. Never run `git add -A` or `git add .` blindly when untracked, generated, or sensitive files may exist. Clarify first if staged changes conflict with the requested scope.
- When one file mixes unrelated edits in a non-interactive shell, or when unstaged edits could mask an intermediate commit failure during splitting, follow [references/splitting-hunks.md](references/splitting-hunks.md).
- Review `git diff --cached` before running `git commit`. Never pass `--no-verify` unless explicitly requested, or `--amend` unless asked or confirmed. On hook failure, fix and re-stage in-scope causes, or report the blocking hook and reason.
- Run applicable build and test checks on committed code, reporting missing dependencies or config blocking a check.
- Confirm each commit with `git show --stat -1` and `git status --short`.

## Fold follow-up edits into local commits

Rewrite unpushed local commits only when asked or confirmed. Before running `git-absorb`, `--fixup`, `--amend`, or `rebase --autosquash`, read [references/rewriting-history.md](references/rewriting-history.md) for the required safety checks, folding commands, conflict recovery, and post-rewrite verification.

## Write clear commit messages

- Match recent subject formats (`scope: subject` or `type(scope): subject`). For Conventional Commits, pick a type (`fix`, `feat`, etc.) and a scope for the affected component. Write imperative subjects (*"If applied, this commit will `<subject>`"*), around 50 characters, no trailing period, with a blank line before the body.
- A subject alone suffices for a simple change. For non-trivial changes, write the message fresh (never reuse a stale message file) and follow the repository's body convention or template; if neither exists, use `Problem:` for the observable need and `Solution:` for how the change addresses it.
- Bind every `Solution:` point directly to `Problem:` rather than listing every diff hunk. If a staged edit does not serve `Problem:`, split it into a separate commit instead of forcing it into `Solution:`; broaden `Problem:` only when all staged edits genuinely share one logical need.
- Re-check the subject after drafting the body so it covers the entire staged change rather than only the initial task or part of `Solution:`. If one concise subject cannot cover every `Solution:` point without joining unrelated actions, split the commit.
- For higher-risk or behavior-changing commits, add compact `Verified:` (exact checks run, baseline or mutation check, and counts) and `Not verified:` (untested environments, live accounts, or skipped suites) sections. Support scope and performance claims with the diff or measurements; use prose for a single point and bullets for distinct points:

```text
fix(export): preserve leading zeros in account IDs

Problem:
Exporting account ID 00123 produces 123 in the CSV. On import, that row
no longer matches the original account.

Solution:
Write the account ID to the CSV using its original string value instead of
coercing it to a number.

Verified:
- pytest tests/test_export.py: 14 pass (new round-trip test for 00123 red on HEAD before fix).

Not verified:
- Excel locale auto-formatting on Windows.
```

References: Chris Beams, *How to Write a Git Commit Message*; Kim Herzig and Andreas Zeller, *The Impact of Tangled Code Changes* (MSR 2013); Leslie Lamport, *State the Problem Before Describing the Solution* (ACM SIGSOFT SEN 1978).
